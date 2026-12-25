package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2192: 1:1 Android ports of 7 Railway line & quad-track pure rule
 * engines from `Sources/GameCore/Railway/`:
 *
 * 1. `LineAcquisition.swift` -> [LineAcquisitionEngine]
 * 2. `LineCapacity.swift` -> [LineCapacityEngine]
 * 3. `LineJourney.swift` -> [LineJourneyEngine]
 * 4. `LineRoutePreference.swift` -> [LineRoutePreferenceEngine]
 * 5. `LineRunIndex.swift` -> [LineRunIndexEngine]
 * 6. `LineRuns.swift` -> [LineRunsEngine]
 * 7. `QuadTrackBinding.swift` -> [QuadTrackBindingEngine]
 *
 * Includes bare Swift source SHA-256 locks for all 7 files, constant & enum
 * parity checks, zero-float / JDK 17 deterministic API guard, 8 real
 * `SaveFixtures/` JSON round-trips, 5 Swift 6.4.4 golden SHA-256 sweeps
 * (1,673 lines produced by unmodified `Sources/GameCore/`), and targeted unit
 * tests covering every remaining command, cache, audit, and verified Swift quirk.
 */
class RailwayLinesEnginesTest {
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

    private fun swiftListString(items: List<Any>): String =
        items.joinToString(prefix = "[", postfix = "]", separator = ", ")

    private fun swiftQuotedListString(items: List<String>): String =
        items.joinToString(prefix = "[", postfix = "]", separator = ", ") { "\"$it\"" }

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

    /** Real TrackGeometry + TrainRoute + TrackResources test harness matching GameCore topology. */
    private class TestTrackWorld {
        private val nodeCoords = LinkedHashMap<TrackNodeID, WorldCoordinate>()
        private val rawEdges = ArrayList<RawEdge>()
        val platforms = ArrayList<TrackPlatform>()
        private var nextNode = 1L
        private var nextEdge = 1L

        private data class RawEdge(
            val id: TrackEdgeID,
            val from: TrackNodeID,
            val to: TrackNodeID,
            val curve: TrackClearanceCurve,
            val geometry: TrackGeometry,
        )

        fun addNode(x: Long, y: Long, z: Long = 0L): TrackNodeID {
            val id = TrackNodeID.node(nextNode++)
            nodeCoords[id] = WorldCoordinate(x, y, z)
            return id
        }

        fun addEdge(
            from: TrackNodeID,
            to: TrackNodeID,
            curve: TrackClearanceCurve = TrackClearanceCurve.Straight,
        ): TrackEdgeID {
            val id = TrackEdgeID.edge(nextEdge++)
            val geo = checkNotNull(
                TrackGeometry.of(
                    start = nodeCoords.getValue(from),
                    end = nodeCoords.getValue(to),
                    curve = curve,
                ),
            )
            rawEdges += RawEdge(id = id, from = from, to = to, curve = curve, geometry = geo)
            return id
        }

        fun addPlatform(station: StationID, edge: TrackEdgeID, start: Long, end: Long): TrackPlatform {
            val p = TrackPlatform(station = station.rawValue, edge = edge, start = start, end = end)
            platforms += p
            return p
        }

        fun buildRouteNetwork(): LineRoutePreferenceEngine.NetworkSnapshot {
            val endsByNode = LinkedHashMap<TrackNodeID, MutableList<Pair<TrackEdgeID, WorldCoordPlanVector>>>()
            for (nodeId in nodeCoords.keys) endsByNode[nodeId] = ArrayList()
            for (edge in rawEdges) {
                endsByNode.getValue(edge.from) += edge.id to edge.geometry.startDirection
                endsByNode.getValue(edge.to) += edge.id to edge.geometry.endDirection
            }
            val nodes = nodeCoords.keys.sorted().map { nodeId ->
                val rawEnds = endsByNode.getValue(nodeId).sortedBy { it.first }
                val nodeEnds = rawEnds.map { (edgeId, dir) ->
                    val exits = rawEnds.filter { (otherId, otherDir) ->
                        otherId != edgeId && dir.isOpposite(otherDir)
                    }.map { it.first }
                    LineRoutePreferenceEngine.NodeEnd(edge = edgeId, direction = dir, exits = exits)
                }
                LineRoutePreferenceEngine.Node(id = nodeId, ends = nodeEnds)
            }
            val edges = rawEdges.sortedBy { it.id }.map {
                LineRoutePreferenceEngine.Edge(id = it.id, from = it.from, to = it.to, length = it.geometry.length)
            }
            return LineRoutePreferenceEngine.NetworkSnapshot(
                nodes = nodes,
                edges = edges,
                platforms = platforms.sorted(),
            )
        }

        fun buildEmptyRunPlatNetwork(routeNet: LineRoutePreferenceEngine.NetworkSnapshot): EmptyRunPlatNetwork {
            val iNodes = routeNet.nodes.map { n ->
                InterlockingNode(
                    id = n.id.number,
                    ends = n.ends.map { InterlockingNodeEnd(edge = it.edge.number, exits = it.exits.map { e -> e.number }) },
                )
            }
            val iEdges = routeNet.edges.map { e ->
                InterlockingEdge(id = e.id.number, from = e.from.number, to = e.to.number, length = e.length)
            }
            return EmptyRunPlatNetwork(
                track = InterlockingNetwork(nodes = iNodes, edges = iEdges),
                platforms = routeNet.platforms.map { it.toEmptyRunPlat() },
            )
        }

        fun buildResourcesNetwork(routeNet: LineRoutePreferenceEngine.NetworkSnapshot): TrackResourcesNetwork {
            val rNodes = routeNet.nodes.map { n ->
                TrackResourcesNode(
                    id = n.id,
                    ends = n.ends.map { TrackResourcesNodeEnd(edge = it.edge, exits = it.exits) },
                )
            }
            val rEdges = routeNet.edges.map { e ->
                TrackResourcesEdge(id = e.id, from = e.from, to = e.to, length = e.length)
            }
            return TrackResourcesNetwork(nodes = rNodes, edges = rEdges, platforms = routeNet.platforms)
        }

        fun makeRoutingOps(routeNet: LineRoutePreferenceEngine.NetworkSnapshot): LineRoutePreferenceEngine.RoutingOps {
            val erp = buildEmptyRunPlatNetwork(routeNet)
            return object : LineRoutePreferenceEngine.RoutingOps {
                override fun path(
                    start: TrainPosition,
                    toStation: StationID,
                    length: Long,
                    eligible: Set<EmptyRunPlatBerth>?,
                    keepingLeft: Boolean,
                    memo: LineRoutePreferenceEngine.PathMemo,
                ): EmptyRunPlatPath? = shortestPathToStation(routeNet, start, toStation, length, eligible)

                override fun trafficPath(
                    start: TrainPosition,
                    toStation: StationID,
                    length: Long,
                    only: EmptyRunPlatBerth?,
                    keepingLeft: Boolean,
                ): EmptyRunPlatPath? = shortestPathToStation(routeNet, start, toStation, length, only?.let { setOf(it) })

                override fun turnedRound(placement: LineRunsEngine.TrainPlacement): LineRunsEngine.TrainPlacement {
                    val onEdge = placement.position as TrainPosition.OnEdge
                    val rev = erp.turnedRound(
                        EmptyRunPlatPlacement(
                            position = EmptyRunPlatPosition(onEdge.traversal, onEdge.offset),
                            trailEdges = placement.trailEdges.map { it.number },
                            length = placement.length,
                        ),
                    )
                    return LineRunsEngine.TrainPlacement(
                        position = TrainPosition.OnEdge(rev.position.traversal, rev.position.offset),
                        trailEdges = rev.trailEdges.map(TrackEdgeID::edge),
                        length = rev.length,
                    )
                }

                override fun placementAfter(
                    placement: LineRunsEngine.TrainPlacement,
                    path: EmptyRunPlatPath,
                ): LineRunsEngine.TrainPlacement {
                    val onEdge = placement.position as TrainPosition.OnEdge
                    val moved = erp.placementAfter(
                        EmptyRunPlatPlacement(
                            position = EmptyRunPlatPosition(onEdge.traversal, onEdge.offset),
                            trailEdges = placement.trailEdges.map { it.number },
                            length = placement.length,
                        ),
                        path,
                    )
                    return LineRunsEngine.TrainPlacement(
                        position = TrainPosition.OnEdge(moved.position.traversal, moved.position.offset),
                        trailEdges = moved.trailEdges.map(TrackEdgeID::edge),
                        length = moved.length,
                    )
                }
            }
        }

        private sealed interface SearchPlace {
            data class Start(val traversal: TrackTraversal, val offset: Long) : SearchPlace
            data class Enter(val traversal: TrackTraversal) : SearchPlace
            data class Arrive(val berth: EmptyRunPlatBerth) : SearchPlace
        }

        private fun shortestPathToStation(
            net: LineRoutePreferenceEngine.NetworkSnapshot,
            start: TrainPosition,
            toStation: StationID,
            length: Long,
            eligible: Set<EmptyRunPlatBerth>?,
        ): EmptyRunPlatPath? {
            val onEdge = start as? TrainPosition.OnEdge ?: return null
            val startTrav = TrackTraversal.fromInterlocking(onEdge.traversal)
            val startEdge = net.edge(startTrav.edge) ?: return null
            if (onEdge.offset !in 0L..startEdge.length) return null
            val destinations = net.berths(toStation, length).filter { eligible == null || it in eligible }
            if (destinations.isEmpty()) return null
            val berthsByTrav = destinations.groupBy { TrackTraversal.fromInterlocking(it.traversal) }
            val startPlace = SearchPlace.Start(startTrav, onEdge.offset)
            val route = TrainRoute.shortest<SearchPlace>(
                start = startPlace,
                isDestination = { it is SearchPlace.Arrive },
                next = { place ->
                    when (place) {
                        is SearchPlace.Start -> {
                            val steps = ArrayList<Pair<SearchPlace, Long>>()
                            for (b in berthsByTrav[place.traversal].orEmpty()) {
                                if (b.offset >= place.offset) {
                                    steps += SearchPlace.Arrive(b) to (b.offset - place.offset)
                                }
                            }
                            val rem = startEdge.length - place.offset
                            for (exit in net.transitionsAfter(place.traversal)) {
                                steps += SearchPlace.Enter(exit) to rem
                            }
                            steps
                        }

                        is SearchPlace.Enter -> {
                            val edge = net.edge(place.traversal.edge)!!
                            val steps = ArrayList<Pair<SearchPlace, Long>>()
                            for (b in berthsByTrav[place.traversal].orEmpty()) {
                                steps += SearchPlace.Arrive(b) to b.offset
                            }
                            for (exit in net.transitionsAfter(place.traversal)) {
                                steps += SearchPlace.Enter(exit) to edge.length
                            }
                            steps
                        }

                        is SearchPlace.Arrive -> emptyList()
                    }
                },
            ) ?: return null
            val arrive = route.last() as SearchPlace.Arrive
            val entered = route.dropLast(1).map { (it as SearchPlace.Enter).traversal.toInterlocking() }
            val lastEdgeLen = net.edge(TrackEdgeID.edge(arrive.berth.traversal.edge))!!.length
            val dist = if (entered.isEmpty()) {
                arrive.berth.offset - onEdge.offset
            } else {
                var d = startEdge.length - onEdge.offset
                for (i in 0 until entered.size - 1) {
                    d += net.edge(TrackEdgeID.edge(entered[i].edge))!!.length
                }
                d + arrive.berth.offset
            }
            return EmptyRunPlatPath(
                traversals = entered,
                end = if (arrive.berth.offset == lastEdgeLen) null else arrive.berth.offset,
                distance = dist,
            )
        }
    }

    // region 1. Swift source SHA-256 locks, constants, enums, zero-float & JDK 17 guard

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "LineAcquisition.swift" to "fce49e6d5b0d615340431b3110c99903b261b040cf22c951e26fa965b3013211",
            "LineCapacity.swift" to "c6a36bd4bc5c361d0fc07dfcfef6541e0ce1346c972dbd30117da01e28d9a7db",
            "LineJourney.swift" to "8ee1d2e9bb33c0c1b52af5b2a05ea6ec6412ce503fd675dc20fa20d9e56dde3c",
            "LineRoutePreference.swift" to "88c5eeef302cb7d1d2e84a8023919fcc6f9176d28347e4b4b303a19038c853b9",
            "LineRunIndex.swift" to "2b5de3d6cfa373ee37b1803fa6d2daff742f0cedec2fd200212fba4eed39c9a3",
            "LineRuns.swift" to "364dfb8cdef04b37b58550f3ff702dfc382e61e2419b3f6e19afe81cbc35eadf",
            "QuadTrackBinding.swift" to "135fc57cbd24c21ece8285cfec9c2601f25b6052a6805f4dceb43ca7140ae06b",
        )
        assertEquals(7, locks.size)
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
    fun constantsAndEnumsMatchSwiftSources() {
        fun intConst(file: String, name: String): Long {
            val match = checkNotNull(
                Regex("""static let $name(?:: Int64)? = ([\d_]+)\s""").find(swift(file)),
            ) { "$name in $file" }
            return match.groupValues[1].replace("_", "").toLong()
        }

        fun moneyConst(file: String, name: String): Long {
            val match = checkNotNull(
                Regex("""static let $name = Money\(([\d_]+)\)""").find(swift(file)),
            ) { "$name in $file" }
            return match.groupValues[1].replace("_", "").toLong()
        }

        // LineAcquisition constants & enums
        assertEquals(moneyConst("Railway/LineAcquisition.swift", "maximumMonthlyFee"), LineAcquisitionEngine.MAXIMUM_MONTHLY_FEE.amount)
        assertEquals(intConst("Railway/LineAcquisition.swift", "maximumDailyRiders"), LineAcquisitionEngine.MAXIMUM_DAILY_RIDERS)
        assertEquals(moneyConst("Railway/LineAcquisition.swift", "valuePerDailyRider"), LineAcquisitionEngine.VALUE_PER_DAILY_RIDER.amount)
        assertEquals(intConst("Railway/LineAcquisition.swift", "maximumNameLength").toInt(), LineAcquisitionEngine.MAXIMUM_NAME_LENGTH)
        assertEquals(intConst("Railway/LineAcquisition.swift", "stateTrackAccessPermille"), LineAcquisitionEngine.STATE_TRACK_ACCESS_PERMILLE)
        assertEquals(intConst("Railway/LineAcquisition.swift", "stateTrackCentsPerKilometre"), LineAcquisitionEngine.STATE_TRACK_CENTS_PER_KILOMETRE)
        assertEquals(4L * 3_600L, LineAcquisitionEngine.SAME_DAY_CUTOFF)
        assertEquals(listOf("railway", "bus"), LineAcquisitionEngine.Kind.entries.map { it.rawValue })
        assertEquals(listOf("branch", "lightRail", "metro"), LineAcquisitionEngine.Tier.entries.map { it.rawValue })

        // LineRoutePreference constants
        assertEquals(intConst("Railway/LineRoutePreference.swift", "maximumAlternates").toInt(), LineRoutePreferenceEngine.MAXIMUM_ALTERNATES)
        assertEquals(500L * WorldCoordinate.UNITS_PER_METRE, LineRoutePreferenceEngine.KEEP_LEFT_TIE_DETOUR_FLOOR)

        // LineRuns constants & enums
        assertEquals(0b111_1111, LineRunsEngine.EVERY_DAY)
        assertEquals(5L * GameTime.SECONDS_PER_MINUTE, LineRunsEngine.EARLIEST_DISPATCH)
        assertEquals(30L * GameTime.SECONDS_PER_MINUTE, LineRunsEngine.LATEST_DISPATCH)
        assertEquals(2L * GameTime.SECONDS_PER_DAY, LineRunsEngine.LATEST_SECOND)
        assertEquals(listOf("local", "express"), LineRunsEngine.RunLane.entries.map { it.rawValue })

        // QuadTrackBinding constants & enums
        assertEquals(intConst("Railway/QuadTrackBinding.swift", "maximumNameLength").toInt(), QuadTrackBindingEngine.MAXIMUM_NAME_LENGTH)
        assertEquals(intConst("Railway/QuadTrackBinding.swift", "maximumCars").toInt(), QuadTrackBindingEngine.MAXIMUM_CARS)
        assertEquals(1L shl 31, QuadTrackBindingEngine.MAXIMUM_CHAINAGE)
        assertEquals(setOf(4, 6), QuadTrackBindingEngine.TRACK_COUNTS)
        val arrBlock = swift("Railway/QuadTrackBinding.swift")
            .substringAfter("public enum Arrangement")
            .substringBefore("public enum BoardRule")
        val arrCases = Regex("""case (\w+)""").findAll(arrBlock).map { it.groupValues[1] }.toList()
        assertEquals(arrCases, QuadTrackBindingEngine.Arrangement.entries.map { it.rawValue })
        val boardBlock = swift("Railway/QuadTrackBinding.swift")
            .substringAfter("public enum BoardRule")
            .substringBefore("public struct Member")
        val boardCases = Regex("""case (\w+)""").findAll(boardBlock).map { it.groupValues[1] }.toList()
        assertEquals(boardCases, QuadTrackBindingEngine.BoardRule.entries.map { it.rawValue })
    }

    @Test
    fun noFloatingPointLocaleDriftingApisOrTopLevelTypeCollisionsInNewEngines() {
        val engineFiles = listOf(
            "LineAcquisitionEngine.kt",
            "LineCapacityEngine.kt",
            "LineJourneyEngine.kt",
            "LineRoutePreferenceEngine.kt",
            "LineRunIndexEngine.kt",
            "LineRunsEngine.kt",
            "QuadTrackBindingEngine.kt",
        )
        val forbiddenApi = Regex("""\b(Double|Float|BreakIterator)\b|java\.time""")
        val topLevelDecl = Regex("""^(?:public |internal |private )?(?:data |sealed |enum |value )?(?:class|interface|object|typealias|fun) (\w+)""", RegexOption.MULTILINE)
        for (file in engineFiles) {
            val expectedObject = file.removeSuffix(".kt")
            val src = StringsAndWiringTestSources
                .repositoryFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/$file")
                .readText()
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "")
                .replace(Regex("//.*"), "")
            val hit = forbiddenApi.find(src)
            assertNull("$file must not use floating point, BreakIterator or java.time (found ${hit?.value})", hit)
            val decls = topLevelDecl.findAll(src).map { it.groupValues[1] }.toList()
            assertEquals("$file must declare only top-level object $expectedObject", listOf(expectedObject), decls)
        }
    }

    // endregion

    // region 2. Real SaveFixtures round-trip checks

    @Test
    fun realSaveFixturesRoundTripAcquisitionsLeftTrackBindingsPreferencesRunsAndRunHours() {
        var acqCount = 0
        var leftCount = 0
        var bindingCount = 0
        var prefCount = 0
        var runCount = 0
        var runHoursCount = 0

        val fixtures = listOf(
            "v66-line-acquisition.json",
            "v73-bus-route.json",
            "v79-track-left.json",
            "v108-state-track.json",
            "v120-line-run-hours.json",
            "v129-quad-track-lanes.json",
            "v130-quad-track-binding.json",
            "v130-kansai-shinkansen-bought.json",
        )
        for (name in fixtures) {
            val root = MultiRegionJsonObject(fixture(name))
            val world = MultiRegionJsonObject(root.value("world"))

            if ("acquisitions" in world.keys) {
                for (item in MultiRegionJson.list(world.value("acquisitions")) { it }) {
                    val decoded = LineAcquisitionEngine.LineAcquisition.fromJson(item)
                    assertTrue("$name acquisition valid", decoded.isValid)
                    assertEquals("$name acquisition round-trip", MultiRegionJson.encode(item), MultiRegionJson.encode(decoded))
                    acqCount += 1
                }
            }
            if ("leftTrack" in world.keys) {
                for (item in MultiRegionJson.list(world.value("leftTrack")) { it }) {
                    val decoded = LineAcquisitionEngine.LeftTrack.fromJson(item)
                    assertTrue("$name leftTrack valid", decoded.isValid)
                    assertEquals("$name leftTrack round-trip", MultiRegionJson.encode(item), MultiRegionJson.encode(decoded))
                    leftCount += 1
                }
            }
            if ("quadTrackBindings" in world.keys) {
                val bindings = world.list("quadTrackBindings", QuadTrackBindingEngine.QuadTrackBinding::fromJson)
                for (binding in bindings) {
                    assertNull("$name binding formProblem", binding.formProblem())
                    bindingCount += 1
                }
                assertEquals(
                    "$name quadTrackBindings round-trip",
                    MultiRegionJson.encode(world.value("quadTrackBindings")),
                    MultiRegionJson.encode(bindings),
                )
            }
            if ("lines" in world.keys) {
                for (lineVal in MultiRegionJson.list(world.value("lines")) { it }) {
                    val lineObj = MultiRegionJsonObject(lineVal)
                    if ("routePreferences" in lineObj.keys) {
                        for (item in MultiRegionJson.list(lineObj.value("routePreferences")) { it }) {
                            val decoded = LineRoutePreferenceEngine.LineRoutePreference.fromJson(item)
                            assertEquals("$name routePreference round-trip", MultiRegionJson.encode(item), MultiRegionJson.encode(decoded))
                            prefCount += 1
                        }
                    }
                    if ("runs" in lineObj.keys) {
                        val rawRuns = MultiRegionJson.list(lineObj.value("runs")) { it }
                        val decodedRuns = rawRuns.map { item ->
                            val decoded = LineRunsEngine.LineRun.fromJson(item)
                            assertEquals("$name lineRun round-trip", MultiRegionJson.encode(item), MultiRegionJson.encode(decoded))
                            runCount += 1
                            decoded
                        }
                        // Indexed lookup agrees with linear scan on real Kansai Shinkansen runs too.
                        if (decodedRuns.isNotEmpty()) {
                            val stops = lineObj.longs("stops").map { StationID(it) }
                            val isRing = lineObj.optional("isRing")?.let { (it as JsonValue.Bool).value } ?: false
                            val runHours = lineObj.optional("runHours")?.let(LineRunsEngine.LineRunHours::fromJson)
                            val lineSnap = LineRunsEngine.ServiceLineSnapshot(
                                id = lineObj.long("id"),
                                stops = stops,
                                isRing = isRing,
                                runs = decodedRuns,
                                runHours = runHours,
                            )
                            val idx = LineRunIndexEngine.LineRunIndex(decodedRuns)
                            val probe = GameTime(8L * 3_600L)
                            assertEquals(lineSnap.dueRuns(probe), LineRunIndexEngine.dueRuns(lineSnap, probe, idx))
                            assertEquals(lineSnap.nextRunChange(probe), LineRunIndexEngine.nextRunChange(lineSnap, probe, idx))
                        }
                    }
                    if ("runHours" in lineObj.keys) {
                        val raw = lineObj.value("runHours")
                        val decoded = LineRunsEngine.LineRunHours.fromJson(raw)
                        assertTrue("$name runHours valid", decoded.isValid)
                        assertEquals("$name runHours round-trip", MultiRegionJson.encode(raw), MultiRegionJson.encode(decoded))
                        runHoursCount += 1
                    }
                }
            }
        }
        assertEquals(6, acqCount)
        assertEquals(1, leftCount)
        assertEquals(2, bindingCount)
        assertEquals(15, prefCount)
        assertEquals(674, runCount)
        assertEquals(1, runHoursCount)
    }

    // endregion

    // region 3. Swift 6.4.4 Golden SHA-256 Sweeps (5 sweeps, 1,673 total lines)

    private fun problemStr(p: QuadTrackBindingEngine.Problem?): String = when (p) {
        null -> "ok"
        is QuadTrackBindingEngine.Problem.DuplicateID -> "dup:${p.id.rawValue}"
        is QuadTrackBindingEngine.Problem.Malformed -> "mal:${p.id.rawValue}"
        is QuadTrackBindingEngine.Problem.InvalidSlot -> "slot:${p.id.rawValue}:${p.slot}"
        is QuadTrackBindingEngine.Problem.UnknownEdge -> "edge:${p.edge.networkNumber ?: 0L}"
        is QuadTrackBindingEngine.Problem.UnknownStation -> "sta:${p.station.rawValue}"
        is QuadTrackBindingEngine.Problem.RangeOutsideEdge -> "range:${p.edge.networkNumber ?: 0L}"
        is QuadTrackBindingEngine.Problem.OverlappingMembers -> "over:${p.edge.networkNumber ?: 0L}"
    }

    private fun gameErrorStr(e: GameError?): String = when (e) {
        null -> "ok"
        is GameError.UnknownLine -> "unknownLine:${e.line}"
        is GameError.LineAlreadyAcquired -> "lineAlreadyAcquired"
        is GameError.InvalidAcquisition -> "invalidAcquisition"
        is GameError.InsufficientFunds -> "insufficientFunds:${e.required.amount}:${e.available.amount}"
        else -> "other:$e"
    }

    @Test
    fun swiftGoldenSweep1QuadTrackBinding() {
        val out = ArrayList<String>()
        val rng = SweepRng(0x2192_0001_517CC1B7uL)
        out += "const:${swiftListString(QuadTrackBindingEngine.TRACK_COUNTS.sorted())}:${QuadTrackBindingEngine.MAXIMUM_CHAINAGE}:${QuadTrackBindingEngine.MAXIMUM_NAME_LENGTH}:${QuadTrackBindingEngine.MAXIMUM_CARS}"

        val arrangements = QuadTrackBindingEngine.Arrangement.entries
        val rules = QuadTrackBindingEngine.BoardRule.entries
        val realNames = listOf(null, "jr:KYOTO", "keihan:MAIN", "test:QUAD", "a/b")
        val faceNames = listOf("A-1", "A-2", "B-1", "ga\u0300", "\u00E0", "C-10", "X")

        for (i in 0 until 200) {
            val tc = if (rng.nextBool()) 4 else 6
            val mCount = 1 + rng.nextInt(5)
            val members = ArrayList<QuadTrackBindingEngine.Member>(mCount)
            for (k in 0 until mCount) {
                val e = 1 + rng.nextInt(8)
                val s = rng.nextInt(tc)
                val r0 = rng.nextLong(10_000L)
                val r1 = r0 + 1L + rng.nextLong(10_000L)
                val c0 = rng.nextLong(50_000L)
                val c1 = c0 + 1L + rng.nextLong(50_000L)
                val rev = rng.nextBool()
                val sg = rng.nextInt(4)
                members += QuadTrackBindingEngine.Member(
                    edge = TrackEdgeID.edge(e),
                    slot = s,
                    range = r0..r1,
                    reversed = rev,
                    corridorStart = c0,
                    corridorEnd = c1,
                    supportGroup = sg,
                )
            }
            val fCount = rng.nextInt(5)
            val faces = ArrayList<QuadTrackBindingEngine.StationFace>()
            val usedFace = HashSet<String>()
            for (k in 0 until fCount) {
                val st = 1 + rng.nextInt(4)
                val fid = faceNames[rng.nextInt(faceNames.size)]
                if (!usedFace.add("$st|$fid")) continue
                val e = 1 + rng.nextInt(8)
                val br = rules[rng.nextInt(rules.size)]
                val isl = if (rng.nextBool()) "I-${rng.nextInt(3)}" else null
                val mc = if (rng.nextBool()) (1 + rng.nextInt(16)) else null
                faces += QuadTrackBindingEngine.StationFace(
                    station = StationID(st.toLong()),
                    faceID = fid,
                    edge = TrackEdgeID.edge(e),
                    boardRule = br,
                    islandID = isl,
                    maxCars = mc,
                )
            }
            val b = QuadTrackBindingEngine.QuadTrackBinding.of(
                id = QuadTrackBindingEngine.QuadTrackBindingID(1L + i),
                realLine = realNames[rng.nextInt(realNames.size)],
                arrangement = arrangements[rng.nextInt(arrangements.size)],
                trackCount = tc,
                members = members,
                stationFaces = faces,
            )
            val js = MultiRegionJson.encode(b)
            val rt = decodeOrNull { QuadTrackBindingEngine.QuadTrackBinding.fromJson(js) }
            out += "qtb:$i:${problemStr(b.formProblem())}:${swiftListString(b.edges.mapNotNull { it.networkNumber })}:${rt == b}:$js"
        }

        val mGood = """{"corridorEnd":10,"corridorStart":0,"edge":1,"range":[0,10],"slot":0}"""
        val badJsons = listOf(
            """{"arrangement":"directionalExpressOuter","id":1,"members":[$mGood]}""",
            """{"arrangement":"directionalExpressOuter","id":1,"members":[$mGood],"trackCount":4}""",
            """{"arrangement":"directionalExpressOuter","id":1,"members":[$mGood],"trackCount":6}""",
            """{"arrangement":"directionalExpressOuter","id":1,"members":[$mGood],"trackCount":5}""",
            """{"arrangement":"directionalExpressOuter","id":1,"members":[$mGood],"trackCount":null}""",
            """{"arrangement":"directionalExpressOuter","id":1,"members":[$mGood],"realLine":null}""",
            """{"arrangement":"directionalExpressOuter","id":1,"members":[$mGood],"realLine":""}""",
            """{"arrangement":"directionalExpressOuter","id":1,"members":[$mGood],"realLine":"${"a".repeat(64)}"}""",
            """{"arrangement":"directionalExpressOuter","id":1,"members":[$mGood],"realLine":"${"a".repeat(65)}"}""",
            """{"arrangement":"directionalExpressOuter","id":1,"members":[$mGood],"stationFaces":[]}""",
            """{"arrangement":"directionalExpressOuter","id":1,"members":[$mGood],"stationFaces":null}""",
            """{"arrangement":"directionalExpressOuter","id":0,"members":[$mGood]}""",
            """{"arrangement":"directionalExpressOuter","id":1,"members":[]}""",
            """{"arrangement":"unknown","id":1,"members":[$mGood]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[{"corridorEnd":10,"corridorStart":0,"edge":1,"range":[0,10],"reversed":false,"slot":0}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[{"corridorEnd":10,"corridorStart":0,"edge":1,"range":[0,10],"reversed":null,"slot":0}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[{"corridorEnd":10,"corridorStart":0,"edge":1,"range":[0,10],"supportGroup":0,"slot":0}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[{"corridorEnd":10,"corridorStart":0,"edge":1,"range":[0,10],"supportGroup":null,"slot":0}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[{"corridorEnd":10,"corridorStart":0,"edge":1,"range":[0,10],"supportGroup":-1,"slot":0}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[{"corridorEnd":10,"corridorStart":0,"edge":0,"range":[0,10],"slot":0}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[{"corridorEnd":10,"corridorStart":0,"edge":1,"range":[5,5],"slot":0}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[{"corridorEnd":10,"corridorStart":0,"edge":1,"range":[10,0],"slot":0}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[{"corridorEnd":10,"corridorStart":0,"edge":1,"range":[0,10,20],"slot":0}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[{"corridorEnd":2147483649,"corridorStart":0,"edge":1,"range":[0,10],"slot":0}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[{"corridorEnd":10,"corridorStart":0,"edge":1,"range":[0,10],"slot":4}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[$mGood],"stationFaces":[{"boardRule":"open","edge":1,"faceID":"X","station":1}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[$mGood],"stationFaces":[{"boardRule":"closed","edge":1,"faceID":"X","station":1}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[$mGood],"stationFaces":[{"edge":1,"faceID":"X","islandID":null,"station":1}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[$mGood],"stationFaces":[{"edge":1,"faceID":"X","maxCars":null,"station":1}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[$mGood],"stationFaces":[{"edge":1,"faceID":"X","maxCars":65,"station":1}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[$mGood],"stationFaces":[{"edge":1,"faceID":"X","station":1},{"edge":2,"faceID":"X","station":1}]}""",
            """{"arrangement":"byLineLocalLeft","id":1,"members":[$mGood],"stationFaces":[{"edge":1,"faceID":"X","station":0}]}""",
        )
        for ((idx, js) in badJsons.withIndex()) {
            val dec = decodeOrNull { QuadTrackBindingEngine.QuadTrackBinding.fromJson(js) }
            out += "qtb-json:$idx:${if (dec != null) MultiRegionJson.encode(dec) else "ERR"}"
        }

        val net = QuadTrackBindingEngine.NetworkSnapshot((1..6).associate { TrackEdgeID.edge(it) to 10_000L })
        val stations = (1..4).map { StationID(it.toLong()) }
        for (i in 0 until 100) {
            val bCount = 1 + rng.nextInt(3)
            val list = ArrayList<QuadTrackBindingEngine.QuadTrackBinding>(bCount)
            for (k in 0 until bCount) {
                val id = QuadTrackBindingEngine.QuadTrackBindingID(
                    if (rng.nextInt(12) == 0) 1L else if (rng.nextInt(15) == 0) 0L else (k + 1).toLong(),
                )
                val tc = if (rng.nextInt(15) == 0) 5 else if (rng.nextBool()) 4 else 6
                val mCount = if (rng.nextInt(15) == 0) 0 else (1 + rng.nextInt(3))
                val ms = ArrayList<QuadTrackBindingEngine.Member>(mCount)
                for (m in 0 until mCount) {
                    val e = if (rng.nextInt(10) == 0) 99 else (1 + rng.nextInt(6))
                    val s = if (rng.nextInt(10) == 0) tc else rng.nextInt(tc)
                    val r0 = rng.nextLong(9_000L)
                    val r1 = if (rng.nextInt(10) == 0) 10_500L else (r0 + 1L + rng.nextLong(1_000L))
                    ms += QuadTrackBindingEngine.Member(
                        edge = TrackEdgeID.edge(e),
                        slot = s,
                        range = r0..r1,
                        corridorStart = 0L,
                        corridorEnd = 500L,
                    )
                }
                val fs = ArrayList<QuadTrackBindingEngine.StationFace>()
                if (rng.nextBool()) {
                    val st = if (rng.nextInt(8) == 0) 9 else (1 + rng.nextInt(4))
                    val fe = if (rng.nextInt(10) == 0) 98 else (1 + rng.nextInt(6))
                    fs += QuadTrackBindingEngine.StationFace(
                        station = StationID(st.toLong()),
                        faceID = "F$k",
                        edge = TrackEdgeID.edge(fe),
                    )
                }
                list += QuadTrackBindingEngine.QuadTrackBinding.of(
                    id = id,
                    arrangement = QuadTrackBindingEngine.Arrangement.DIRECTIONAL_EXPRESS_OUTER,
                    trackCount = tc,
                    members = ms,
                    stationFaces = fs,
                )
            }
            val prob = QuadTrackBindingEngine.validateAllProblem(list, net, stations)
            out += "qtb-val:$i:${problemStr(prob)}"
        }

        val spanChoices = longArrayOf(1L, 2L, 3L, 5L, 100L, 1001L, 50_000L)
        for (i in 0 until 150) {
            val mCount = 1 + rng.nextInt(4)
            val ms = ArrayList<QuadTrackBindingEngine.Member>(mCount)
            for (k in 0 until mCount) {
                val e = if (rng.nextBool()) 7 else (1 + rng.nextInt(3))
                val r0 = rng.nextLong(5_000L)
                val r1 = r0 + 1L + rng.nextLong(5_000L)
                val c0 = rng.nextLong(100L)
                val c1 = c0 + spanChoices[rng.nextInt(spanChoices.size)]
                ms += QuadTrackBindingEngine.Member(
                    edge = TrackEdgeID.edge(e),
                    slot = k % 4,
                    range = r0..r1,
                    reversed = rng.nextBool(),
                    corridorStart = c0,
                    corridorEnd = c1,
                    supportGroup = rng.nextInt(3),
                )
            }
            val fs = listOf(
                QuadTrackBindingEngine.StationFace(StationID(1L), "A", TrackEdgeID.edge(7)),
                QuadTrackBindingEngine.StationFace(StationID(2L), "B", TrackEdgeID.edge(2)),
            )
            val b = QuadTrackBindingEngine.QuadTrackBinding.of(
                id = QuadTrackBindingEngine.QuadTrackBindingID(1L),
                arrangement = QuadTrackBindingEngine.Arrangement.BY_LINE_EXPRESS_LEFT,
                members = ms,
                stationFaces = fs,
            )
            val cut = 1L + rng.nextLong(9_999L)
            val fl = maxOf(0L, cut - rng.nextLong(3L))
            val sl = if (rng.nextInt(10) == 0) 0L else (1L + rng.nextLong(10_000L))
            val split = b.splitting(
                id = TrackEdgeID.edge(7),
                at = cut,
                first = TrackEdgeID.edge(8),
                firstLength = fl,
                second = TrackEdgeID.edge(9),
                secondLength = sl,
            ) { st -> if (st.rawValue == 1L) TrackEdgeID.edge(8) else TrackEdgeID.edge(9) }
            val mStr = split.members.joinToString(",") {
                "${it.edge.networkNumber ?: 0L}:${it.slot}:${it.range.first}..${it.range.last}:${if (it.reversed) 1 else 0}:${it.corridorStart}..${it.corridorEnd}:${it.supportGroup}"
            }
            val fStr = split.stationFaces.joinToString(",") {
                "${it.station.rawValue}:${it.faceID}:${it.edge.networkNumber ?: 0L}"
            }
            out += "qtb-split:$i:$mStr|$fStr"
        }

        for (i in 0 until 80) {
            val oldLen = 4_000L
            val ms = listOf(
                QuadTrackBindingEngine.Member(TrackEdgeID.edge(1), 0, 0L..1_000L, corridorStart = 0L, corridorEnd = 1_000L),
                QuadTrackBindingEngine.Member(TrackEdgeID.edge(1), 1, 1_000L..3_000L, corridorStart = 1_000L, corridorEnd = 3_000L),
                QuadTrackBindingEngine.Member(TrackEdgeID.edge(1), 2, 3_000L..4_000L, corridorStart = 3_000L, corridorEnd = 4_000L),
                QuadTrackBindingEngine.Member(TrackEdgeID.edge(2), 3, 0L..4_000L, corridorStart = 0L, corridorEnd = 4_000L),
            )
            val b = QuadTrackBindingEngine.QuadTrackBinding.of(
                id = QuadTrackBindingEngine.QuadTrackBindingID(1L),
                arrangement = QuadTrackBindingEngine.Arrangement.DIRECTIONAL_EXPRESS_OUTER,
                members = ms,
            )
            val gf = rng.nextLong(4_000L) - 2_000L
            val gt = rng.nextLong(2_000L) - 500L
            val newLen = maxOf(0L, oldLen + gf + gt)
            val res = b.following(
                grown = mapOf(TrackEdgeID.edge(1) to QuadTrackBindingEngine.Growth(gf, gt)),
                was = mapOf(TrackEdgeID.edge(1) to oldLen),
                lengths = mapOf(TrackEdgeID.edge(1) to newLen),
            )
            val mStr = res.members.joinToString(",") { "${it.edge.networkNumber ?: 0L}:${it.slot}:${it.range.first}..${it.range.last}" }
            out += "qtb-follow:$i:$mStr"
        }

        for (i in 0 until 50) {
            val ms = listOf(
                QuadTrackBindingEngine.Member(TrackEdgeID.edge(1), 0, 0L..1_000L, corridorStart = 0L, corridorEnd = 1_000L),
                QuadTrackBindingEngine.Member(TrackEdgeID.edge(2), 1, 500L..2_000L, corridorStart = 500L, corridorEnd = 2_000L),
            )
            val fs = listOf(
                QuadTrackBindingEngine.StationFace(StationID(1L), "A", TrackEdgeID.edge(1)),
                QuadTrackBindingEngine.StationFace(StationID(2L), "B", TrackEdgeID.edge(2)),
            )
            val b = QuadTrackBindingEngine.QuadTrackBinding.of(
                id = QuadTrackBindingEngine.QuadTrackBindingID(1L),
                arrangement = QuadTrackBindingEngine.Arrangement.DIRECTIONAL_EXPRESS_OUTER,
                members = ms,
                stationFaces = fs,
            )
            val e1Len = if (rng.nextBool()) rng.nextLong(1_500L) else null
            val e2Len = if (rng.nextBool()) rng.nextLong(2_500L) else null
            val sts = HashSet<StationID>()
            if (rng.nextBool()) sts += StationID(1L)
            if (rng.nextBool()) sts += StationID(2L)
            val kept = b.keeping(
                standing = { e -> if (e == TrackEdgeID.edge(1)) e1Len else if (e == TrackEdgeID.edge(2)) e2Len else null },
                stations = sts,
            )
            out += if (kept != null) {
                "qtb-keep:$i:${kept.members.size}:${swiftQuotedListString(kept.stationFaces.map { it.faceID })}"
            } else {
                "qtb-keep:$i:nil"
            }
        }

        assertEquals(613, out.size)
        assertEquals("2a60730b7f63d5b35367489b3d0d39f5bbdde28fd484388eee0d344e02931ce7", sha256(out.joinToString("\n")))
    }

    @Test
    fun swiftGoldenSweep2LineAcquisition() {
        val out = ArrayList<String>()
        val rng = SweepRng(0x2192_0002_517CC1B7uL)
        out += "const:${LineAcquisitionEngine.MAXIMUM_MONTHLY_FEE.amount}:${LineAcquisitionEngine.MAXIMUM_DAILY_RIDERS}:${LineAcquisitionEngine.VALUE_PER_DAILY_RIDER.amount}:${LineAcquisitionEngine.MAXIMUM_NAME_LENGTH}:${LineAcquisitionEngine.SAME_DAY_CUTOFF}:${LineAcquisitionEngine.STATE_TRACK_ACCESS_PERMILLE}:${LineAcquisitionEngine.STATE_TRACK_CENTS_PER_KILOMETRE}"
        for (t in LineAcquisitionEngine.Tier.entries) {
            out += "tier:${t.rawValue}:${t.valuePerDailyRider.amount}"
        }

        val fixedSq = longArrayOf(-100L, -1L, 0L, 1L, 64L, 4096L, 40_960_000L, 40_960_001L, 4_096_000_000L, Long.MAX_VALUE / 4L, Long.MAX_VALUE)
        for (sq in fixedSq) {
            out += "fare:$sq:${LineAcquisitionEngine.stateTrackFare(sq).amount}"
        }
        for (i in 0 until 89) {
            val side = rng.nextLong(3_000_000_000L)
            val sq = LineRunsEngine.multiplyReportingOverflow(side, side) ?: Long.MAX_VALUE
            out += "fare-r:$i:${LineAcquisitionEngine.stateTrackFare(sq).amount}"
        }

        val times = longArrayOf(-86_400L, -1L, 0L, 14_399L, 14_400L, 14_401L, 86_399L, 86_400L, 86_400L + 14_399L, 86_400L + 14_400L)
        for (s in times) {
            out += "fsd:$s:${LineAcquisitionEngine.firstServiceDay(GameTime(s))}"
        }
        val feeDollars = longArrayOf(0L, 1L, 14L, 15L, 16L, 29L, 30L, 44L, 45L, 59L, 60L, 400_000_000L, 100_000_000_000L)
        for (d in feeDollars) {
            val acq = LineAcquisitionEngine.LineAcquisition.railway("x", 1L, 0L, Money.ZERO, monthlyFee = Money(d * 100L))
            out += "fee:$d:${acq.dailyFee.amount}"
        }
        val tiers = LineAcquisitionEngine.Tier.entries
        for (i in 0 until 50) {
            val riders = rng.nextLong(LineAcquisitionEngine.MAXIMUM_DAILY_RIDERS + 1L)
            val t = tiers[rng.nextInt(tiers.size)]
            out += "val:$i:${LineAcquisitionEngine.value(riders, t).amount}"
        }

        for (i in 0 until 120) {
            val isBus = rng.nextInt(4) == 0
            val acq = if (isBus) {
                LineAcquisitionEngine.LineAcquisition.bus(
                    realLine = "bus:R$i",
                    busRoute = 1L + i,
                    day = rng.nextLong(500L),
                    value = Money(rng.nextLong(10_000_000L)),
                )
            } else {
                val day = rng.nextLong(500L)
                val hasTrack = rng.nextBool()
                val track = if (hasTrack) (1..(1 + rng.nextInt(4))).map { TrackEdgeID.edge(it + i % 3) } else null
                val fee = if (rng.nextBool()) Money(rng.nextLong(1_000_000L) * 100L) else Money.ZERO
                val fsd = if (rng.nextBool()) (day + rng.nextLong(3L) - 1L) else null
                LineAcquisitionEngine.LineAcquisition.railway(
                    realLine = "tra:L$i",
                    line = 1L + i,
                    day = day,
                    value = Money(rng.nextLong(100_000_000L)),
                    track = track,
                    stateTrack = rng.nextBool(),
                    monthlyFee = fee,
                    firstServiceDay = fsd,
                )
            }
            val js = MultiRegionJson.encode(acq)
            val rt = decodeOrNull { LineAcquisitionEngine.LineAcquisition.fromJson(js) }
            out += "acq:$i:${acq.opens}:${acq.isValid}:${rt == acq}:$js"
        }

        val acqJsons = listOf(
            """{"day":0,"line":1,"realLine":"tra:A","value":100}""",
            """{"day":0,"kind":null,"line":1,"realLine":"tra:A","value":100}""",
            """{"day":0,"kind":"railway","line":1,"realLine":"tra:A","value":100}""",
            """{"busRoute":2,"day":0,"kind":"bus","realLine":"bus:A","value":100}""",
            """{"busRoute":2,"day":0,"kind":"bus","line":1,"realLine":"bus:A","value":100}""",
            """{"busRoute":2,"day":0,"kind":"bus","realLine":"bus:A","stateTrack":true,"value":100}""",
            """{"busRoute":2,"day":0,"kind":"bus","monthlyFee":100,"realLine":"bus:A","value":100}""",
            """{"busRoute":2,"day":0,"firstServiceDay":1,"kind":"bus","realLine":"bus:A","value":100}""",
            """{"busRoute":2,"day":0,"kind":"bus","realLine":"bus:A","track":[1],"value":100}""",
            """{"day":0,"line":1,"monthlyFee":0,"realLine":"tra:A","value":100}""",
            """{"day":0,"line":1,"monthlyFee":null,"realLine":"tra:A","value":100}""",
            """{"day":0,"line":1,"monthlyFee":150,"realLine":"tra:A","value":100}""",
            """{"day":0,"line":1,"monthlyFee":-100,"realLine":"tra:A","value":100}""",
            """{"day":0,"line":1,"monthlyFee":10000000000100,"realLine":"tra:A","value":100}""",
            """{"day":5,"firstServiceDay":null,"line":1,"realLine":"tra:A","value":100}""",
            """{"day":5,"firstServiceDay":5,"line":1,"realLine":"tra:A","value":100}""",
            """{"day":5,"firstServiceDay":6,"line":1,"realLine":"tra:A","value":100}""",
            """{"day":0,"line":1,"realLine":"tra:A","stateTrack":false,"value":100}""",
            """{"day":0,"line":1,"realLine":"tra:A","stateTrack":null,"value":100}""",
            """{"day":0,"line":1,"realLine":"tra:A","track":null,"value":100}""",
            """{"day":0,"line":1,"realLine":"tra:A","track":[],"value":100}""",
            """{"day":0,"line":1,"realLine":"tra:A","track":[1,1],"value":100}""",
            """{"day":0,"line":1,"realLine":"tra:A","track":[0],"value":100}""",
            """{"day":0,"line":0,"realLine":"tra:A","value":100}""",
            """{"day":-1,"line":1,"realLine":"tra:A","value":100}""",
            """{"day":0,"line":1,"realLine":"tra:A","value":-1}""",
            """{"day":0,"line":1,"realLine":"","value":0}""",
            """{"day":0,"line":1,"realLine":"${"x".repeat(65)}","value":0}""",
        )
        for ((idx, js) in acqJsons.withIndex()) {
            val dec = decodeOrNull { LineAcquisitionEngine.LineAcquisition.fromJson(js) }
            out += "acq-json:$idx:${if (dec != null) MultiRegionJson.encode(dec) else "ERR"}"
        }
        val leftJsons = listOf(
            """{"edges":[1,2],"realLine":"tra:A"}""",
            """{"edges":[],"realLine":"tra:A"}""",
            """{"edges":[1,1],"realLine":"tra:A"}""",
            """{"edges":[0],"realLine":"tra:A"}""",
            """{"edges":[1],"realLine":""}""",
        )
        for ((idx, js) in leftJsons.withIndex()) {
            val dec = decodeOrNull { LineAcquisitionEngine.LeftTrack.fromJson(js) }
            out += "left-json:$idx:${if (dec != null) MultiRegionJson.encode(dec) else "ERR"}"
        }

        // World command scenarios matching Swift's makeAcqWorld (balance 50M - 3*100 track - 2*1000 stations = 49,997,700)
        val initialTrackAssets = (1L..3L).map {
            AssetRecord(BuildingSaleAssetKind.TRACK, it, 0L, GameTime(18_000L), Money(100L))
        } + (1L..2L).map {
            AssetRecord(BuildingSaleAssetKind.STATION, it, 0L, GameTime(18_000L), Money(1_000L))
        }
        var w = LineAcquisitionEngine.WorldSnapshot(
            now = GameTime(18_000L),
            economy = GameEconomy(Money(49_997_700L)),
            accounts = CompanyAccounts(
                mode = EconomyMode.MANAGEMENT,
                assets = initialTrackAssets,
                capitalDays = listOf(BuildingSaleCapitalDay(day = 0L, capitalSpending = Money(2_300L))),
            ),
            lineAccounts = LineAccounts(),
            lines = listOf(LineAcquisitionEngine.LineSnapshot(id = 1L, runCount = 1)),
            lineIDsHandedOut = 2L,
            nextBusRouteID = 1L,
            standingEdges = setOf(TrackEdgeID.edge(1), TrackEdgeID.edge(2), TrackEdgeID.edge(3)),
            nextEdgeNumber = 4L,
        )
        val err0 = (LineAcquisitionEngine.recordLineAcquisition(w, 9L, "", -1L) as LineAcquisitionEngine.RecordResult.Failed).error
        out += "w-acq-err0:${gameErrorStr(err0)}"
        val err1 = (LineAcquisitionEngine.recordLineAcquisition(w, 1L, "tra:P", 1000L) as LineAcquisitionEngine.RecordResult.Failed).error
        out += "w-acq-err1:${gameErrorStr(err1)}"
        w = (LineAcquisitionEngine.recordLineAcquisition(
            world = w,
            lineId = 1L,
            realLine = "tra:P",
            dailyRiders = 2L,
            tier = LineAcquisitionEngine.Tier.BRANCH,
            track = listOf(TrackEdgeID.edge(1), TrackEdgeID.edge(2), TrackEdgeID.edge(3)),
            stateTrack = true,
            monthlyFee = Money(300_000L),
        ) as LineAcquisitionEngine.RecordResult.Ok).world
        out += "w-acq-ok:${w.economy.balance.amount}:${LineAcquisitionEngine.runsOnStateTrack(w, 1L)}:${swiftQuotedListString(w.lines[0].runDays.map { it?.toString() ?: "nil" })}:${w.accounts.assets.lastOrNull()?.cost?.amount ?: -1L}:${LineAcquisitionEngine.acquisitionsProblem(w) ?: "nil"}"
        val err2 = (LineAcquisitionEngine.recordLineAcquisition(w, 1L, "", -1L) as LineAcquisitionEngine.RecordResult.Failed).error
        out += "w-acq-err2:${gameErrorStr(err2)}"
        w = LineAcquisitionEngine.settleLineFees(w, day = 0L, time = GameTime(86_400L))
        val feeEntries = w.accounts.entries.filter { it.kind == LedgerEntry.Kind.DAILY_LINE_FEE }.map { it.amount.amount }
        out += "w-acq-fee:${w.economy.balance.amount}:${swiftListString(feeEntries)}"
        w = LineAcquisitionEngine.splitAcquiredTrack(w, TrackEdgeID.edge(2), TrackEdgeID.edge(10), TrackEdgeID.edge(11))
        out += "w-acq-split1:${swiftListString(LineAcquisitionEngine.acquisition(w, "tra:P")?.track?.mapNotNull { it.networkNumber }.orEmpty())}"
        w = LineAcquisitionEngine.forgetAcquisition(w, 1L)
        out += "w-acq-forget:${w.acquisitions.size}:${swiftQuotedListString(w.leftTrack.map { "${it.realLine}:${swiftListString(it.edges.mapNotNull { e -> e.networkNumber })}" })}:${swiftListString(LineAcquisitionEngine.trackLeft(w, "tra:P").mapNotNull { it.networkNumber })}"
        w = LineAcquisitionEngine.splitAcquiredTrack(w, TrackEdgeID.edge(3), TrackEdgeID.edge(12), TrackEdgeID.edge(13))
        out += "w-acq-split2:${swiftQuotedListString(w.leftTrack.map { "${it.realLine}:${swiftListString(it.edges.mapNotNull { e -> e.networkNumber })}" })}"

        // layStateTrack test
        val lw0 = LineAcquisitionEngine.WorldSnapshot(
            now = GameTime(3_600L),
            economy = GameEconomy(Money(9_997_700L)),
            accounts = CompanyAccounts(
                mode = EconomyMode.MANAGEMENT,
                assets = initialTrackAssets,
                capitalDays = listOf(BuildingSaleCapitalDay(day = 0L, capitalSpending = Money(2_300L))),
            ),
            standingEdges = setOf(TrackEdgeID.edge(1), TrackEdgeID.edge(2), TrackEdgeID.edge(3)),
            nextEdgeNumber = 4L,
        )
        val balBefore = lw0.economy.balance.amount
        val assetsBefore = lw0.accounts.assets.size
        val capBefore = lw0.accounts.capitalDays.first().capitalSpending.amount
        val layRes = LineAcquisitionEngine.layStateTrack(lw0) { cur ->
            val newEdge = TrackEdgeID.edge(cur.nextEdgeNumber)
            val addedAsset = AssetRecord(BuildingSaleAssetKind.TRACK, newEdge.number, 0L, cur.now, Money(200L))
            val updatedCap = cur.accounts.capitalDays.map { it.copy(capitalSpending = it.capitalSpending + Money(200L)) }
            LineAcquisitionEngine.BodyOutcome.Ok(
                cur.copy(
                    accounts = cur.accounts.copy(assets = cur.accounts.assets + addedAsset, capitalDays = updatedCap),
                    standingEdges = cur.standingEdges + newEdge,
                    nextEdgeNumber = cur.nextEdgeNumber + 1L,
                ),
            )
        }
        val lw = layRes.world
        out += "w-lay:${lw.economy.balance.amount == balBefore}:${lw.economy.unlimitedFunds}:${lw.accounts.assets.size == assetsBefore}:${(lw.accounts.capitalDays.firstOrNull()?.capitalSpending?.amount ?: 0L) == capBefore}:${lw.standingEdges.size}"

        // Decision 2194: acquisitionsProblem refuses line = 0 and line = -1
        val qw0 = lw0.copy(
            lineIDsHandedOut = 2L,
            acquisitions = listOf(LineAcquisitionEngine.LineAcquisition.railway("tra:Z", 0L, 0L, Money.ZERO)),
        )
        out += "w-quirk-line0:${LineAcquisitionEngine.acquisitionsProblem(qw0) ?: "nil"}"
        val qwNeg = lw0.copy(
            lineIDsHandedOut = 2L,
            acquisitions = listOf(LineAcquisitionEngine.LineAcquisition.railway("tra:Z", -1L, 0L, Money.ZERO)),
        )
        out += "w-quirk-lineNeg:${LineAcquisitionEngine.acquisitionsProblem(qwNeg) ?: "nil"}"

        assertEquals(341, out.size)
        assertEquals("5a7f50f862e7f601936efc35adbcbc3fb9ca02a35f238508d2218f814e44fe4a", sha256(out.joinToString("\n")))
    }

    @Test
    fun swiftGoldenSweep3LineRunsAndIndex() {
        val out = ArrayList<String>()
        val rng = SweepRng(0x2192_0003_517CC1B7uL)
        out += "const:${LineRunsEngine.EVERY_DAY}:${LineRunsEngine.EARLIEST_DISPATCH}:${LineRunsEngine.LATEST_DISPATCH}:${LineRunsEngine.LATEST_SECOND}"

        val lanes = listOf(null, LineRunsEngine.RunLane.LOCAL, LineRunsEngine.RunLane.EXPRESS)

        for (i in 0 until 100) {
            val stopCount = 5
            val isRing = rng.nextInt(3) == 0
            val from = rng.nextInt(stopCount)
            var to = rng.nextInt(stopCount)
            if (!isRing && to == from) to = (from + 1) % stopCount
            val way = if (isRing) {
                if (rng.nextBool()) EmptyRunPlatRingDirection.INNER else EmptyRunPlatRingDirection.OUTER
            } else {
                null
            }
            val baseStart = rng.nextLong(86_000L)
            val dummy = LineRunsEngine.LineRun(from = from, to = to, times = emptyList(), way = way)
            val along = dummy.stopsAlong(stopCount)
            val between = along.drop(1).dropLast(1)
            val passes = ArrayList<Int>()
            if (between.isNotEmpty() && rng.nextBool()) {
                for (s in between) {
                    if (rng.nextInt(3) == 0) passes += s
                }
            }
            val callCount = along.size - passes.size
            var t = baseStart
            val times = ArrayList<LineRunsEngine.LineRunTime>(callCount)
            for (k in 0 until callCount) {
                val arr = t
                val dep = arr + rng.nextLong(120L)
                times += LineRunsEngine.LineRunTime(arrival = arr, departure = dep)
                t = dep + 60L + rng.nextLong(300L)
            }
            val days = if (rng.nextBool()) LineRunsEngine.EVERY_DAY else (1 + rng.nextInt(LineRunsEngine.EVERY_DAY))
            val lane = if (isRing) null else lanes[rng.nextInt(lanes.size)]
            val run = LineRunsEngine.LineRun(from = from, to = to, times = times, days = days, way = way, passes = passes, lane = lane)
            val js = MultiRegionJson.encode(run)
            val rt = decodeOrNull { LineRunsEngine.LineRun.fromJson(js) }
            out += "run:$i:${run.isValid(stopCount, isRing)}:${run.isOutbound}:${swiftListString(run.calls(stopCount))}:${rt == run}:$js"
        }

        val hCases = listOf(
            -1L to 100L,
            0L to 0L,
            100L to 99L,
            0L to (LineRunsEngine.LATEST_SECOND - 1L),
            0L to LineRunsEngine.LATEST_SECOND,
        )
        for ((f, l) in hCases) {
            val h = LineRunsEngine.LineRunHours(f, l)
            out += "hours:$f:$l:${h.isValid}:${MultiRegionJson.encode(h)}"
        }
        val runBadJsons = listOf(
            """{"from":0,"times":[[100,100],[200,200]],"to":1}""",
            """{"days":null,"from":0,"times":[[100,100],[200,200]],"to":1}""",
            """{"from":0,"passes":[],"times":[[100,100],[200,200]],"to":1}""",
            """{"from":0,"passes":null,"times":[[100,100],[200,200]],"to":1}""",
            """{"from":0,"lane":null,"times":[[100,100],[200,200]],"to":1,"way":null}""",
            """{"from":0,"times":[[100]],"to":1}""",
        )
        for ((idx, js) in runBadJsons.withIndex()) {
            val dec = decodeOrNull { LineRunsEngine.LineRun.fromJson(js) }
            out += "run-json:$idx:${if (dec != null) MultiRegionJson.encode(dec) else "ERR"}"
        }

        val lastDay = Long.MAX_VALUE / GameTime.SECONDS_PER_DAY
        val extremeDays = longArrayOf(Long.MIN_VALUE, -3L, -1L, 0L, 1L, 6L, lastDay - 2L, lastDay - 1L, lastDay, lastDay + 1L, Long.MAX_VALUE)
        val fitRuns = listOf(
            LineRunsEngine.LineRun(0, 1, emptyList()),
            LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(0L, 0L), LineRunsEngine.LineRunTime(100L, 100L))),
            LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(25_000L, 25_000L), LineRunsEngine.LineRunTime(25_164L, 25_164L))),
            LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(25_000L, 25_000L), LineRunsEngine.LineRunTime(25_165L, 25_165L))),
            LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(LineRunsEngine.LATEST_SECOND - 1L, LineRunsEngine.LATEST_SECOND - 1L))),
        )
        for ((ri, r) in fitRuns.withIndex()) {
            for (d in extremeDays) {
                out += "fits:$ri:$d:${r.lastSecond?.toString() ?: "nil"}:${r.fitsOnDay(d)}:${r.fitsListingEveryCall(d)}:${LineRunIndexEngine.fits(r.lastSecond, d)}"
            }
        }

        for (i in 0 until 40) {
            val isRing = rng.nextBool()
            val stops = (1..6).map { StationID(it.toLong()) }
            val count = 1 + rng.nextInt(12)
            val runs = ArrayList<LineRunsEngine.LineRun>(count)
            for (r in 0 until count) {
                val from = rng.nextInt(6)
                var to = rng.nextInt(6)
                if (!isRing && from == to) to = (from + 1) % 6
                val way = if (isRing) {
                    if (rng.nextBool()) EmptyRunPlatRingDirection.INNER else EmptyRunPlatRingDirection.OUTER
                } else {
                    null
                }
                val dummy = LineRunsEngine.LineRun(from, to, emptyList(), way = way)
                val along = dummy.stopsAlong(6)
                val between = along.drop(1).dropLast(1)
                val passes = if (between.isNotEmpty() && rng.nextInt(3) == 0) listOf(between[rng.nextInt(between.size)]) else emptyList()
                val dep = rng.nextLong(200L) * 300L
                val times = (0 until (along.size - passes.size)).map { k ->
                    val s = dep + k.toLong() * 180L
                    LineRunsEngine.LineRunTime(s, s + if (k == 0) 0L else 30L)
                }
                val lane = if (isRing) null else lanes[rng.nextInt(lanes.size)]
                val days = if (rng.nextBool()) LineRunsEngine.EVERY_DAY else (1 + rng.nextInt(LineRunsEngine.EVERY_DAY))
                runs += LineRunsEngine.LineRun(from, to, times, days, way, passes, lane)
            }
            val runDays = runs.map { if (rng.nextInt(3) == 0) null else rng.nextLong(5L) }
            val runHours = if (rng.nextBool()) {
                val f = rng.nextLong(40_000L)
                LineRunsEngine.LineRunHours(f, f + rng.nextLong(40_000L))
            } else {
                null
            }
            val line = LineRunsEngine.ServiceLineSnapshot(
                id = 1L,
                stops = stops,
                isRing = isRing,
                runs = runs,
                runDays = runDays,
                runHours = runHours,
            )
            val idx = LineRunIndexEngine.LineRunIndex(runs)
            val now = GameTime(rng.nextLong(4L * 86_400L) - 3_600L)
            val audit = LineRunsEngine.AnswerAudit()
            val dueScan = line.dueRuns(now)
            val dueIdx = LineRunIndexEngine.dueRuns(line, now, idx, audit = audit)
            val nxtScan = line.nextRunChange(now)
            val nxtIdx = LineRunIndexEngine.nextRunChange(line, now, idx, audit = audit)
            val pending0 = LineRunIndexEngine.pendingRunStarts(line, leaving = 0, way = null, at = now.seconds, index = idx)
            val serve = (0 until 6).joinToString("/") { a ->
                (0 until 6).joinToString("") { b -> if (a == b) "-" else if (line.runsServe(a, b)) "1" else "0" }
            }
            val extras = if (isRing) {
                val pIn = line.ringRunPaths(EmptyRunPlatRingDirection.INNER)
                val pOut = line.ringRunPaths(EmptyRunPlatRingDirection.OUTER)
                "ring:${swiftListString(pIn.laps)}:${swiftQuotedListString(pIn.arcs.map { "${it.start}+${it.legs}" })}:${swiftListString(pOut.laps)}:${swiftQuotedListString(pOut.arcs.map { "${it.start}+${it.legs}" })}"
            } else {
                "lin:${swiftQuotedListString(line.runStretches(true).map { "${it.first}..${it.last}" })}:${swiftListString(line.runStretchCalls(true).map { swiftListString(it) })}:${swiftQuotedListString(line.runStretches(false).map { "${it.first}..${it.last}" })}:${swiftListString(line.runStretchCalls(false).map { swiftListString(it) })}"
            }
            out += "idx:$i:can=${line.canHave(runs)}:hw=${line.runHeadway}:dueEq=${dueScan == dueIdx}:due=${swiftQuotedListString(dueIdx.map { "${it.run}@${it.day}" })}:nxtEq=${nxtScan == nxtIdx}:nxt=${nxtIdx?.seconds?.toString() ?: "nil"}:p0=${swiftListString(pending0)}:srv=$serve:$extras"
        }

        fun mkTimes(n: Int, s: Long = 600L): List<LineRunsEngine.LineRunTime> =
            (0 until n).map { LineRunsEngine.LineRunTime(s + it.toLong() * 180L, s + it.toLong() * 180L) }
        val sets = listOf(
            listOf(
                LineRunsEngine.LineRun(0, 3, mkTimes(4), lane = null),
                LineRunsEngine.LineRun(0, 3, mkTimes(4, 900L), lane = LineRunsEngine.RunLane.EXPRESS),
            ),
            listOf(
                LineRunsEngine.LineRun(0, 3, mkTimes(3), lane = LineRunsEngine.RunLane.EXPRESS),
                LineRunsEngine.LineRun(0, 3, mkTimes(4), lane = LineRunsEngine.RunLane.LOCAL),
            ),
            listOf(
                LineRunsEngine.LineRun(0, 3, mkTimes(3), passes = listOf(0), lane = LineRunsEngine.RunLane.EXPRESS),
                LineRunsEngine.LineRun(1, 3, mkTimes(3), lane = LineRunsEngine.RunLane.LOCAL),
            ),
            listOf(
                LineRunsEngine.LineRun(0, Int.MAX_VALUE, mkTimes(3), lane = LineRunsEngine.RunLane.EXPRESS),
                LineRunsEngine.LineRun(Int.MIN_VALUE, Int.MAX_VALUE, mkTimes(3), lane = LineRunsEngine.RunLane.EXPRESS),
                LineRunsEngine.LineRun(0, 3, mkTimes(4), lane = LineRunsEngine.RunLane.LOCAL),
            ),
            listOf(
                LineRunsEngine.LineRun(4, 1, mkTimes(4), way = EmptyRunPlatRingDirection.INNER, lane = LineRunsEngine.RunLane.EXPRESS),
                LineRunsEngine.LineRun(0, 3, mkTimes(4), lane = LineRunsEngine.RunLane.LOCAL),
            ),
        )
        val queries = listOf(emptyList(), listOf(0), listOf(0, 1, 2, 3), listOf(1, 2, 3), listOf(4, 5, 0, 1))
        for ((si, rs) in sets.withIndex()) {
            val line = LineRunsEngine.ServiceLineSnapshot(1L, (1..6).map { StationID(it.toLong()) }, runs = rs)
            val idx = LineRunIndexEngine.LineRunIndex(rs)
            val ans = queries.joinToString(",") { q ->
                val a = line.lane(q)?.rawValue ?: "nil"
                val b = LineRunIndexEngine.lane(line, q, idx)?.rawValue ?: "nil"
                "$a=$b"
            }
            out += "lane-edge:$si:${idx.lanesGoThroughEveryRun}:$ans"
        }

        val stops5 = (1..5).map { StationID(it.toLong()) }
        val run1 = LineRunsEngine.LineRun(
            0,
            4,
            listOf(
                LineRunsEngine.LineRunTime(600L, 600L),
                LineRunsEngine.LineRunTime(700L, 760L),
                LineRunsEngine.LineRunTime(800L, 800L),
                LineRunsEngine.LineRunTime(1000L, 1060L),
            ),
            passes = listOf(2),
        )
        val trip1 = LineRunsEngine.RunTrip(turnsFirst = true, legs = emptyList(), turnbacks = listOf(1, 3))
        val tt1 = trip1.timetable(run1, stops5, day = 1L, sentOutAt = GameTime(86_400L + 580L))
        out += "rt-tt1:${tt1.joinToString(",") { "${it.station.rawValue}:${it.arrival.seconds}:${it.departure.seconds}:${if (it.reverses) 1 else 0}" }}"

        val run2 = LineRunsEngine.LineRun(
            3,
            1,
            listOf(
                LineRunsEngine.LineRunTime(600L, 600L),
                LineRunsEngine.LineRunTime(610L, 620L),
                LineRunsEngine.LineRunTime(630L, 630L),
                LineRunsEngine.LineRunTime(640L, 640L),
            ),
            way = EmptyRunPlatRingDirection.INNER,
        )
        val trip2 = LineRunsEngine.RunTrip(turnsFirst = false, legs = emptyList(), turnbacks = emptyList())
        val tt2 = trip2.timetable(run2, stops5, day = 0L, sentOutAt = GameTime(590L))
        out += "rt-tt2:${tt2.joinToString(",") { "${it.station.rawValue}:${it.arrival.seconds}:${it.departure.seconds}:${if (it.reverses) 1 else 0}" }}"

        assertEquals(214, out.size)
        assertEquals("6c970bd37b65f0efca890bb095f8744f7d232af2ee53cb9507414a09a092a396", sha256(out.joinToString("\n")))
    }

    @Test
    fun swiftGoldenSweep4LineRoutePreference() {
        val out = ArrayList<String>()
        val rng = SweepRng(0x2192_0004_517CC1B7uL)
        out += "const:${LineRoutePreferenceEngine.MAXIMUM_ALTERNATES}"

        val lanes = listOf(null, LineRunsEngine.RunLane.LOCAL, LineRunsEngine.RunLane.EXPRESS)
        for (i in 0 until 100) {
            val from = rng.nextInt(6)
            var to = rng.nextInt(6)
            if (to == from) to = (from + 1) % 6
            val st = 1L + to
            val pEdge = TrackEdgeID.edge(1 + rng.nextInt(5))
            val pStart = rng.nextLong(2_000L)
            val pEnd = pStart + 512L + rng.nextLong(2_000L)
            val plat = TrackPlatform(st, pEdge, pStart, pEnd)
            val tracks = if (rng.nextBool()) {
                emptyList()
            } else {
                listOf(
                    TrackTraversal(TrackEdgeID.edge(1 + rng.nextInt(5)), if (rng.nextBool()) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD),
                    TrackTraversal(pEdge, if (rng.nextBool()) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD),
                )
            }
            val alts = ArrayList<TrackPlatform>()
            val altCount = rng.nextInt(4)
            for (k in 0 until altCount) {
                val candidate = TrackPlatform(st, TrackEdgeID.edge(10 + k), 0L, 1024L)
                if (candidate != plat) alts += candidate
            }
            val pref = LineRoutePreferenceEngine.LineRoutePreference(from, to, tracks, plat, alts, lanes[rng.nextInt(lanes.size)])
            val js = MultiRegionJson.encode(pref)
            val rt = decodeOrNull { LineRoutePreferenceEngine.LineRoutePreference.fromJson(js) }
            out += "pref:$i:${pref.hasValidAlternates}:${pref.platformList?.size ?: 0}:${rt == pref}:$js"
        }

        val badPrefJsons = listOf(
            """{"from":0,"platform":{"edge":1,"end":1000,"start":0,"station":2},"to":1,"tracks":[]}""",
            """{"alternates":[],"from":0,"platform":{"edge":1,"end":1000,"start":0,"station":2},"to":1,"tracks":[]}""",
            """{"alternates":null,"from":0,"platform":{"edge":1,"end":1000,"start":0,"station":2},"to":1,"tracks":[]}""",
            """{"from":0,"lane":null,"platform":{"edge":1,"end":1000,"start":0,"station":2},"to":1,"tracks":[]}""",
            """{"from":0,"lane":"local","platform":{"edge":1,"end":1000,"start":0,"station":2},"to":1,"tracks":[]}""",
            """{"from":1,"platform":{"edge":1,"end":1000,"start":0,"station":2},"to":1,"tracks":[]}""",
            """{"from":0,"platform":{"edge":1,"end":1000,"start":0,"station":2},"to":1,"tracks":[{"edge":0,"forward":true}]}""",
            """{"from":0,"platform":{"edge":1,"end":1000,"start":0,"station":2},"to":1,"tracks":[{"edge":2,"forward":true}]}""",
            """{"alternates":[{"edge":1,"end":1000,"start":0,"station":2}],"from":0,"platform":{"edge":1,"end":1000,"start":0,"station":2},"to":1,"tracks":[]}""",
            """{"alternates":[{"edge":2,"end":1000,"start":0,"station":3}],"from":0,"platform":{"edge":1,"end":1000,"start":0,"station":2},"to":1,"tracks":[]}""",
            """{"alternates":[{"edge":2,"end":1000,"start":0,"station":2},{"edge":3,"end":1000,"start":0,"station":2},{"edge":4,"end":1000,"start":0,"station":2},{"edge":5,"end":1000,"start":0,"station":2}],"from":0,"platform":{"edge":1,"end":1000,"start":0,"station":2},"to":1,"tracks":[]}""",
        )
        for ((idx, js) in badPrefJsons.withIndex()) {
            val dec = decodeOrNull { LineRoutePreferenceEngine.LineRoutePreference.fromJson(js) }
            out += "pref-json:$idx:${if (dec != null) MultiRegionJson.encode(dec) else "ERR"}"
        }

        for (i in 0 until 100) {
            val m = 2 + rng.nextInt(7)
            val n = 2 + rng.nextInt(7)
            val old = (0 until m).map { StationID(1L + rng.nextInt(6)) }
            val new = (0 until n).map { StationID(1L + rng.nextInt(6)) }
            val moved = LineRoutePreferenceEngine.stopIndices(old, new)
            out += "lcs:$i:${moved.joinToString(",") { it?.toString() ?: "nil" }}"
        }

        for (i in 0 until 60) {
            val pShared = LineRoutePreferenceEngine.LineRoutePreference(0, 1, platform = TrackPlatform(2L, TrackEdgeID.edge(1), 0L, 512L), lane = null)
            val pLocal = LineRoutePreferenceEngine.LineRoutePreference(0, 1, platform = TrackPlatform(2L, TrackEdgeID.edge(2), 0L, 512L), lane = LineRunsEngine.RunLane.LOCAL)
            val pExpress = LineRoutePreferenceEngine.LineRoutePreference(0, 1, platform = TrackPlatform(2L, TrackEdgeID.edge(3), 0L, 512L), lane = LineRunsEngine.RunLane.EXPRESS)
            val list = ArrayList<LineRoutePreferenceEngine.LineRoutePreference>()
            if (rng.nextBool()) list += pShared
            if (rng.nextBool()) list += pLocal
            if (rng.nextBool()) list += pExpress
            val ask = lanes[rng.nextInt(lanes.size)]
            var calls = 0
            val found = LineRoutePreferenceEngine.preference(list, 0, 1) { calls += 1; ask }
            val direct = LineRoutePreferenceEngine.preference(list, 0, 1, ask)
            out += "lane-pref:$i:$calls:${found == direct}:${found?.platform?.edge?.networkNumber ?: 0L}"
        }

        // Real double-track network with cubic S-curve crossovers
        val tw = TestTrackWorld()
        val xs = longArrayOf(1024L, 5120L, 9216L, 13312L, 29696L)
        for (y in longArrayOf(4096L, 4352L)) {
            for (x in xs) tw.addNode(x, y)
        }
        for (k in 1..4) tw.addEdge(TrackNodeID.node(k), TrackNodeID.node(k + 1))
        for (k in 6..9) tw.addEdge(TrackNodeID.node(k), TrackNodeID.node(k + 1))
        tw.addEdge(TrackNodeID.node(2), TrackNodeID.node(8), TrackClearanceCurve.Cubic(CatalogPlanPoint(7168L, 4096L), CatalogPlanPoint(7168L, 4352L)))
        tw.addEdge(TrackNodeID.node(8), TrackNodeID.node(4), TrackClearanceCurve.Cubic(CatalogPlanPoint(11264L, 4352L), CatalogPlanPoint(11264L, 4096L)))
        val sa = StationID(1L)
        val sb = StationID(2L)
        tw.addPlatform(sa, TrackEdgeID.edge(1), 1024L, 3072L)
        tw.addPlatform(sa, TrackEdgeID.edge(5), 1024L, 3072L)
        tw.addPlatform(sb, TrackEdgeID.edge(4), 1024L, 3072L)
        val platB1 = tw.addPlatform(sb, TrackEdgeID.edge(8), 1024L, 3072L)
        val routeNet = tw.buildRouteNetwork()
        val ops = tw.makeRoutingOps(routeNet)
        val mainLine = LineRoutePreferenceEngine.ServiceLineSnapshot(id = 1L, stops = listOf(sa, sb))
        var world = LineRoutePreferenceEngine.WorldSnapshot(network = routeNet, lines = listOf(mainLine))
        val choices = LineRoutePreferenceEngine.lineRouteChoices(world, 1L, 0, 1, ops = ops)
        out += "w-choices:${choices.size}:${choices.joinToString(";") { c -> "${c.platform.edge.networkNumber ?: 0L}:${c.tracks.joinToString(".") { "${it.edge.networkNumber ?: 0L}${if (it.direction == TrackEdgeDirection.FORWARD) "+" else "-"}" }}" }}"
        val start = TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 3072L)
        val walkCross = LineRoutePreferenceEngine.LineRoutePreference(
            from = 0,
            to = 1,
            tracks = listOf(1, 9, 7, 8).map { TrackTraversal(TrackEdgeID.edge(it), TrackEdgeDirection.FORWARD) },
            platform = platB1,
        )
        val pCross = LineRoutePreferenceEngine.preferredPath(world, start, walkCross, 0L, ops = ops)!!
        out += "w-cross:${pCross.distance}:${LineRoutePreferenceEngine.crossovers(routeNet, pCross)}:${swiftQuotedListString(pCross.traversals.map { "${it.edge}" })}"
        val startRow1 = TrainPosition.OnEdge(InterlockingTraversal(5L, InterlockingDirection.FORWARD), 3072L)
        val autoPath = ops.path(startRow1, sb, 0L, null, false, LineRoutePreferenceEngine.PathMemo())!!
        val joined = LineRoutePreferenceEngine.joiningPreferredPath(routeNet, startRow1, walkCross, 0L, autoPath)
        out += "w-join:${joined?.distance ?: -1L}:${swiftQuotedListString(joined?.traversals?.map { "${it.edge}" }.orEmpty())}"
        world = world.copy(keepLeft = true)
        val pOnly = LineRoutePreferenceEngine.LineRoutePreference(0, 1, platform = platB1)
        val pKeep = LineRoutePreferenceEngine.preferredPath(world, start, pOnly, 0L, ops = ops)
        out += "w-keepleft:${pKeep?.distance ?: -1L}:${swiftQuotedListString(pKeep?.traversals?.map { "${it.edge}" }.orEmpty())}"

        val brokenWalk = LineRoutePreferenceEngine.LineRoutePreference(
            from = 0,
            to = 1,
            tracks = listOf(1, 7, 1, 8).map { TrackTraversal(TrackEdgeID.edge(it), TrackEdgeDirection.FORWARD) },
            platform = platB1,
        )
        val joinedBroken = LineRoutePreferenceEngine.joiningPreferredPath(routeNet, startRow1, brokenWalk, 0L, autoPath)
        out += "w-join-quirk:${joinedBroken?.distance ?: -1L}:${swiftQuotedListString(joinedBroken?.traversals?.map { "${it.edge}" }.orEmpty())}"

        val s1 = StationID(1L)
        val s2 = StationID(2L)
        val s3 = StationID(3L)
        val s4 = StationID(4L)
        val pLocalAB = LineRoutePreferenceEngine.LineRoutePreference(0, 1, platform = TrackPlatform(2L, TrackEdgeID.edge(2), 0L, 512L), lane = LineRunsEngine.RunLane.LOCAL)
        val pExpAB = LineRoutePreferenceEngine.LineRoutePreference(0, 1, platform = TrackPlatform(2L, TrackEdgeID.edge(1), 0L, 512L), lane = LineRunsEngine.RunLane.EXPRESS)
        val pExpBD = LineRoutePreferenceEngine.LineRoutePreference(1, 3, platform = TrackPlatform(4L, TrackEdgeID.edge(3), 0L, 512L))
        val qLine = LineRoutePreferenceEngine.ServiceLineSnapshot(
            id = 1L,
            stops = listOf(s1, s2, s3, s4),
            routePreferences = listOf(pExpAB, pLocalAB, pExpBD),
            runs = listOf(
                LineRunsEngine.LineRun(
                    0,
                    3,
                    listOf(
                        LineRunsEngine.LineRunTime(600L, 600L),
                        LineRunsEngine.LineRunTime(900L, 960L),
                        LineRunsEngine.LineRunTime(1200L, 1260L),
                        LineRunsEngine.LineRunTime(1500L, 1500L),
                    ),
                    lane = LineRunsEngine.RunLane.LOCAL,
                ),
                LineRunsEngine.LineRun(
                    0,
                    3,
                    listOf(
                        LineRunsEngine.LineRunTime(780L, 780L),
                        LineRunsEngine.LineRunTime(1080L, 1140L),
                        LineRunsEngine.LineRunTime(1620L, 1620L),
                    ),
                    passes = listOf(2),
                    lane = LineRunsEngine.RunLane.EXPRESS,
                ),
            ),
        )
        out += "qline-valid:${qLine.validRoutePreferences}"
        val movedMap = LineRoutePreferenceEngine.stopIndices(listOf(s1, s2, s3, s4), listOf(s1, s3, s2, s4))
        val qLine2 = LineRoutePreferenceEngine.ServiceLineSnapshot(id = 1L, stops = listOf(s1, s3, s2, s4))
        out += "qline-moved:${swiftQuotedListString(qLine2.movedRoutes(qLine.routePreferences, 0, movedMap).map { "${it.from}->${it.to}:${it.lane?.rawValue ?: "nil"}" })}"

        val trA = LineRoutePreferenceEngine.TrainSnapshot(
            id = TrainID(1L),
            timetable = listOf(
                ScheduledStop(s1, GameTime(0L), GameTime(60L)),
                ScheduledStop(s2, GameTime(120L), GameTime(180L), reverses = true),
                ScheduledStop(s1, GameTime(240L), GameTime(240L)),
            ),
        )
        val b0 = EmptyRunPlatBerth(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 1024L)
        val svcA = LineRoutePreferenceEngine.TrafficService(
            trA,
            listOf(
                LineRoutePreferenceEngine.TrafficPoint(s1, 0, true, b0),
                LineRoutePreferenceEngine.TrafficPoint(s2, 1, true, b0),
                LineRoutePreferenceEngine.TrafficPoint(s1, 2, true, b0),
            ),
        )
        val svcB = LineRoutePreferenceEngine.TrafficService(
            trA,
            listOf(
                LineRoutePreferenceEngine.TrafficPoint(s1, 0, true, b0),
                LineRoutePreferenceEngine.TrafficPoint(s2, 1, true, b0),
            ),
        )
        val common = LineRoutePreferenceEngine.preferredTrafficCommon(svcA, svcB)
        out += "traffic-common:${common.joinToString("|") { seq -> seq.joinToString(",") { "${it.ai}:${it.bi}" } }}"

        assertEquals(280, out.size)
        assertEquals("ec6b16e613663edbc4afbe725512fe64d6152f48e14db0b6eb5b85146a057f93", sha256(out.joinToString("\n")))
    }

    @Test
    fun swiftGoldenSweep5LineJourneyAndCapacity() {
        val out = ArrayList<String>()
        val rng = SweepRng(0x2192_0005_517CC1B7uL)

        val usageCases = listOf(
            -10L to 5L, 0L to 3L, 0L to 0L, 1L to 0L, 1L to 3L, 660L to 11L, 281L to 5L, 300L to 7L,
            Long.MAX_VALUE to 1L, Long.MAX_VALUE to 2L, Long.MAX_VALUE to 1439L, Long.MAX_VALUE to 1440L,
            Long.MAX_VALUE to 1441L, Long.MAX_VALUE to Long.MAX_VALUE,
            (Long.MAX_VALUE / 1440L) to 1L, (Long.MAX_VALUE / 1440L + 1L) to 1L,
        )
        for ((w, h) in usageCases) {
            out += "usage:$w:$h:${LineCapacityEngine.ServiceCapacityProfile.usage(w, h)}"
        }
        for (i in 0 until 84) {
            val w = rng.nextLong(100_000L)
            val h = 1L + rng.nextLong(1_440L)
            out += "usage-r:$i:${LineCapacityEngine.ServiceCapacityProfile.usage(w, h)}"
        }
        for (i in 0 until 40) {
            val minHw = 2L + rng.nextLong(40L)
            val rt = 1L + rng.nextLong(200L)
            val ring = rng.nextBool()
            val single = rng.nextBool()
            val prof = LineCapacityEngine.ServiceCapacityProfile(if (single) listOf(minHw * 60L) else listOf(0L), minHw, single)
            out += "cap-max:$i:${prof.maximum(rt, ring)}"
        }

        val stops3 = listOf(StationID(1L), StationID(2L), StationID(3L))
        val startPos = TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 1024L)
        val emptyPath = EmptyRunPlatPath(emptyList(), 1024L, 0L)
        for (i in 0 until 20) {
            val dh = LineJourneyEngine.DeadheadRun(
                from = stops3[0],
                to = stops3[2],
                seconds = if (rng.nextBool()) Long.MAX_VALUE - 10L else rng.nextLong(3000L),
                turnsBack = rng.nextBool(),
            )
            val trip = LineJourneyEngine.LineTrip(
                turnsFirst = rng.nextBool(),
                journey = LineJourneyEngine.LineJourney(startPos, emptyList(), 0L),
                deadhead = dh,
            )
            val tt = trip.timetable(stops3, GameTime(rng.nextLong(10_000L)))
            out += "tt-dh:$i:${tt?.joinToString(",") { "${it.station.rawValue}:${it.arrival.seconds}:${it.departure.seconds}:${if (it.reverses) 1 else 0}" } ?: "nil"}"
        }
        for (i in 0 until 20) {
            val legs = listOf(
                LineJourneyEngine.LineLeg(0, 1, emptyPath, 100L),
                LineJourneyEngine.LineLeg(1, 2, emptyPath, 120L),
                LineJourneyEngine.LineLeg(2, 0, emptyPath, 110L),
            )
            val j = LineJourneyEngine.LineJourney(startPos, legs, 510L, isRing = true, dwellSeconds = 45L)
            val trip = LineJourneyEngine.LineTrip(rng.nextBool(), j)
            val dispatchSec = if (i == 19) Long.MAX_VALUE - 100L else rng.nextLong(50_000L)
            val tt = trip.timetable(stops3, GameTime(dispatchSec))
            out += "tt-ring:$i:${tt?.joinToString(",") { "${it.station.rawValue}:${it.arrival.seconds}:${it.departure.seconds}:${if (it.reverses) 1 else 0}" } ?: "nil"}"
        }
        for (i in 0 until 20) {
            val legs = listOf(
                LineJourneyEngine.LineLeg(0, 1, emptyPath, 100L),
                LineJourneyEngine.LineLeg(1, 2, emptyPath, 120L),
                LineJourneyEngine.LineLeg(2, 1, emptyPath, 120L),
                LineJourneyEngine.LineLeg(1, 0, emptyPath, 100L),
            )
            val tb = if (rng.nextBool()) listOf(1, 3) else emptyList()
            val j = LineJourneyEngine.LineJourney(startPos, legs, 800L, isRing = false, intermediateTurnbacks = tb, dwellSeconds = 50L, terminalDwellSeconds = 130L)
            val trip = LineJourneyEngine.LineTrip(rng.nextBool(), j)
            val dispatchSec = if (i == 19) Long.MAX_VALUE - 200L else rng.nextLong(50_000L)
            val tt = trip.timetable(stops3, GameTime(dispatchSec))
            out += "tt-lin:$i:${tt?.joinToString(",") { "${it.station.rawValue}:${it.arrival.seconds}:${it.departure.seconds}:${if (it.reverses) 1 else 0}" } ?: "nil"}"
        }

        val svcWorld = LineJourneyEngine.WorldSnapshot(
            lines = listOf(
                LineJourneyEngine.ServiceLineSnapshot(1L, listOf(StationID(1L), StationID(2L)), window = LineJourneyEngine.ServiceWindow.Hours(360, 1500)),
                LineJourneyEngine.ServiceLineSnapshot(2L, listOf(StationID(1L), StationID(2L)), window = LineJourneyEngine.ServiceWindow.AllDay),
            ),
        )
        val sampleSecs = longArrayOf(-86_400L, -3_600L, -61L, -60L, -1L, 0L, 59L * 60L, 60L * 60L, 359L * 60L, 360L * 60L, 420L * 60L, 600L * 60L, 960L * 60L, 1200L * 60L, 1260L * 60L, 1439L * 60L, 1440L * 60L)
        for (s in sampleSecs) {
            val lvls = LineJourneyEngine.serviceLevels(svcWorld, GameTime(s)).joinToString(",") { it?.rawValue ?: "nil" }
            out += "svclvl:$s:$lvls"
        }

        fun makeJourneyAndCapacityOps(
            tw: TestTrackWorld,
            routeNet: LineRoutePreferenceEngine.NetworkSnapshot,
            jWorld: LineJourneyEngine.WorldSnapshot,
        ): Pair<LineJourneyEngine.JourneyOps, LineCapacityEngine.CapacityOps> {
            val rOps = tw.makeRoutingOps(routeNet)
            val resNet = tw.buildResourcesNetwork(routeNet)
            val rWorld = LineRoutePreferenceEngine.WorldSnapshot(network = routeNet)
            val capWorld = LineCapacityEngine.WorldSnapshot(
                isTrafficControlEnabled = jWorld.isTrafficControlEnabled,
                edgeLengths = routeNet.edges.associate { it.id to it.length },
            )
            lateinit var jOps: LineJourneyEngine.JourneyOps
            val cOps = object : LineCapacityEngine.CapacityOps {
                override fun berths(of: StationID, length: Long): List<EmptyRunPlatBerth> = routeNet.berths(of, length)
                override fun hasPath(from: TrainPosition, toStation: StationID, length: Long): Boolean =
                    rOps.path(from, toStation, length, null, false, LineRoutePreferenceEngine.PathMemo()) != null
                override fun parallelTracks(between: StationID, and: StationID): Int =
                    TrackResourcesEngine.parallelTracks(resNet, between, and)
                override fun journey(
                    of: LineCapacityEngine.ServiceLineSnapshot,
                    service: Int,
                    direction: EmptyRunPlatRingDirection,
                ): LineJourneyEngine.LineJourney? {
                    val jl = jWorld.line(of.id)!!
                    return LineJourneyEngine.journey(jWorld, jl, service, direction, jOps)
                }
                override fun trafficStretches(from: TrainPosition, along: EmptyRunPlatPath): List<TrackStretch> =
                    LineRoutePreferenceEngine.trafficStretches(routeNet, from, along)
                override fun placementAfter(
                    placement: LineRunsEngine.TrainPlacement,
                    path: EmptyRunPlatPath,
                ): LineRunsEngine.TrainPlacement = rOps.placementAfter(placement, path)
            }
            fun toCapLine(l: LineJourneyEngine.ServiceLineSnapshot) = LineCapacityEngine.ServiceLineSnapshot(
                id = l.id,
                stops = l.stops,
                isRing = l.isRing,
                trains = l.trains,
                patternCalls = l.patterns.map { it.calls },
                patternTrains = l.patterns.map { it.trains },
            )
            jOps = object : LineJourneyEngine.JourneyOps {
                override fun berths(of: StationID, length: Long): List<EmptyRunPlatBerth> = routeNet.berths(of, length)
                override fun linePath(
                    line: LineJourneyEngine.ServiceLineSnapshot,
                    from: Int,
                    to: Int,
                    start: TrainPosition,
                    length: Long,
                    routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
                ): EmptyRunPlatPath? = LineRoutePreferenceEngine.linePath(
                    world = rWorld,
                    line = LineRoutePreferenceEngine.ServiceLineSnapshot(line.id, line.stops, line.isRing),
                    from = from,
                    to = to,
                    start = start,
                    length = length,
                    routes = routes,
                    ops = rOps,
                )
                override fun matchedRoutes(
                    journey: LineJourneyEngine.LineJourney,
                    routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
                    start: LineRunsEngine.TrainPlacement,
                ): Int = LineRoutePreferenceEngine.matchedRoutes(rWorld, journey, routes, start, rOps)
                override fun turnedRound(placement: LineRunsEngine.TrainPlacement): LineRunsEngine.TrainPlacement =
                    rOps.turnedRound(placement)
                override fun placementAfter(
                    placement: LineRunsEngine.TrainPlacement,
                    path: EmptyRunPlatPath,
                ): LineRunsEngine.TrainPlacement = rOps.placementAfter(placement, path)
                override fun capacityLayout(of: LineJourneyEngine.ServiceLineSnapshot): LineCapacityEngine.LineCapacityLayout =
                    LineCapacityEngine.capacityLayout(capWorld, toCapLine(of), cOps)
                override fun capacityProfile(
                    of: LineJourneyEngine.ServiceLineSnapshot,
                    service: Int,
                    journey: LineJourneyEngine.LineJourney,
                    layout: LineCapacityEngine.LineCapacityLayout,
                    outer: LineJourneyEngine.LineJourney?,
                ): LineCapacityEngine.ServiceCapacityProfile =
                    LineCapacityEngine.capacityProfile(toCapLine(of), service, journey, layout, outer)
            }
            return jOps to cOps
        }

        // Real single-track short line
        run {
            val tw = TestTrackWorld()
            for (x in longArrayOf(1024L, 3072L, 5120L)) tw.addNode(x, 4096L)
            tw.addEdge(TrackNodeID.node(1), TrackNodeID.node(2))
            tw.addEdge(TrackNodeID.node(2), TrackNodeID.node(3))
            val sw = StationID(1L)
            val se = StationID(2L)
            tw.addPlatform(sw, TrackEdgeID.edge(1), 512L, 1024L)
            tw.addPlatform(se, TrackEdgeID.edge(2), 512L, 1024L)
            val lastPlat = tw.addPlatform(se, TrackEdgeID.edge(2), 1536L, 2048L)
            val net = tw.buildRouteNetwork()
            val route = LineRoutePreferenceEngine.LineRoutePreference(
                0,
                1,
                listOf(
                    TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD),
                    TrackTraversal(TrackEdgeID.edge(2), TrackEdgeDirection.FORWARD),
                ),
                lastPlat,
            )
            val line = LineJourneyEngine.ServiceLineSnapshot(
                id = 1L,
                stops = listOf(sw, se),
                routePreferences = listOf(route),
                trainsInService = LineJourneyEngine.TrainsInService(peak = 4, offPeak = 2, low = 1),
            )
            for (tc in listOf(false, true)) {
                for (real in listOf(false, true)) {
                    val jw = LineJourneyEngine.WorldSnapshot(listOf(line), isTrafficControlEnabled = tc, realisticOperation = real)
                    val (jOps, _) = makeJourneyAndCapacityOps(tw, net, jw)
                    val j = LineJourneyEngine.lineJourney(jw, 1L, ops = jOps)!!
                    val lay = jOps.capacityLayout(line)
                    val prof = if (lay.blocks.isEmpty()) null else jOps.capacityProfile(line, 0, j, lay, null)
                    out += "w-single:$tc:$real:rt=${j.roundTripSeconds}/${j.roundTripMinutes}:legs=${swiftListString(j.legs.map { it.seconds })}:max=${LineJourneyEngine.lineMaximumTrains(jw, 1L, ops = jOps) ?: -1}:tis=${LineJourneyEngine.lineTrainsInService(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, ops = jOps) ?: -1}:hw=${LineJourneyEngine.lineHeadway(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, ops = jOps) ?: -1L}:loads=${swiftListString(LineJourneyEngine.lineSegmentLoads(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, ops = jOps).orEmpty())}:blocks=${swiftListString(lay.blocks.map { swiftListString(it) })}:pass=${swiftListString(lay.passing.sorted())}:work=${swiftListString(prof?.work.orEmpty())}"
                }
            }
        }

        // Real single-track WITH passing loop + 2 patterns
        run {
            val tw = TestTrackWorld()
            tw.addNode(1024L, 4096L) // 1
            tw.addNode(5120L, 4096L) // 2
            tw.addNode(9216L, 4096L) // 3
            tw.addNode(13312L, 4096L) // 4
            tw.addNode(17408L, 4096L) // 5
            tw.addNode(21504L, 4096L) // 6
            tw.addNode(9216L, 4608L) // 7
            tw.addNode(13312L, 4608L) // 8
            tw.addEdge(TrackNodeID.node(1), TrackNodeID.node(2))
            tw.addEdge(TrackNodeID.node(2), TrackNodeID.node(3))
            tw.addEdge(TrackNodeID.node(3), TrackNodeID.node(4))
            tw.addEdge(TrackNodeID.node(4), TrackNodeID.node(5))
            tw.addEdge(TrackNodeID.node(5), TrackNodeID.node(6))
            tw.addEdge(TrackNodeID.node(2), TrackNodeID.node(7), TrackClearanceCurve.Cubic(CatalogPlanPoint(7168L, 4096L), CatalogPlanPoint(7168L, 4608L)))
            tw.addEdge(TrackNodeID.node(7), TrackNodeID.node(8))
            tw.addEdge(TrackNodeID.node(8), TrackNodeID.node(5), TrackClearanceCurve.Cubic(CatalogPlanPoint(15360L, 4608L), CatalogPlanPoint(15360L, 4096L)))
            val sw = StationID(1L)
            val sm = StationID(2L)
            val se = StationID(3L)
            tw.addPlatform(sw, TrackEdgeID.edge(1), 1024L, 3072L)
            tw.addPlatform(sm, TrackEdgeID.edge(3), 1024L, 3072L)
            tw.addPlatform(sm, TrackEdgeID.edge(7), 1024L, 3072L)
            tw.addPlatform(se, TrackEdgeID.edge(5), 1024L, 3072L)
            val net = tw.buildRouteNetwork()
            val line = LineJourneyEngine.ServiceLineSnapshot(
                id = 1L,
                stops = listOf(sw, sm, se),
                trainsInService = LineJourneyEngine.TrainsInService(1, 1, 1),
                patterns = listOf(
                    LineJourneyEngine.PatternSnapshot(listOf(0, 1), trainsInService = LineJourneyEngine.TrainsInService(2, 2, 2)),
                    LineJourneyEngine.PatternSnapshot(listOf(1, 2), trainsInService = LineJourneyEngine.TrainsInService(2, 2, 2)),
                ),
            )
            val jw = LineJourneyEngine.WorldSnapshot(listOf(line), isTrafficControlEnabled = true)
            val (jOps, cOps) = makeJourneyAndCapacityOps(tw, net, jw)
            val capWorld = LineCapacityEngine.WorldSnapshot(true, edgeLengths = net.edges.associate { it.id to it.length })
            val capLine = LineCapacityEngine.ServiceLineSnapshot(1L, line.stops, patternCalls = listOf(listOf(0, 1), listOf(1, 2)))
            val lay = LineCapacityEngine.capacityLayout(capWorld, capLine, cOps)
            val j0 = LineJourneyEngine.lineJourney(jw, 1L, ops = jOps)!!
            val j1 = LineJourneyEngine.lineJourney(jw, 1L, pattern = 0, ops = jOps)!!
            val j2 = LineJourneyEngine.lineJourney(jw, 1L, pattern = 1, ops = jOps)!!
            val profs = LineCapacityEngine.capacityProfiles(capWorld, capLine, listOf(j0, j1, j2), cOps)
            out += "w-loop:blocks=${swiftListString(lay.blocks.map { swiftListString(it) })}:pass=${swiftListString(lay.passing.sorted())}:rt=${swiftListString(listOf(j0.roundTripSeconds, j1.roundTripSeconds, j2.roundTripSeconds))}:work=${swiftListString(profs.map { swiftListString(it?.work.orEmpty()) })}:minHw=${swiftListString(profs.map { it?.minimumHeadway ?: -1L })}:tis=${swiftListString(listOf(LineJourneyEngine.lineTrainsInService(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, ops = jOps) ?: -1, LineJourneyEngine.lineTrainsInService(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, pattern = 0, ops = jOps) ?: -1, LineJourneyEngine.lineTrainsInService(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, pattern = 1, ops = jOps) ?: -1))}:hw=${swiftListString(listOf(LineJourneyEngine.lineHeadway(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, ops = jOps) ?: -1L, LineJourneyEngine.lineHeadway(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, pattern = 0, ops = jOps) ?: -1L, LineJourneyEngine.lineHeadway(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, pattern = 1, ops = jOps) ?: -1L))}:loads=${swiftListString(LineJourneyEngine.lineSegmentLoads(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, ops = jOps).orEmpty())}"
        }

        // Real single-track ring + the lap's own terminal dwell (Decision 2194)
        run {
            val tw = TestTrackWorld()
            val pts = listOf(
                6144L to 4096L, 18432L to 4096L,
                20480L to 6144L, 20480L to 18432L,
                18432L to 20480L, 6144L to 20480L,
                4096L to 18432L, 4096L to 6144L,
            )
            for ((x, y) in pts) tw.addNode(x, y)
            tw.addEdge(TrackNodeID.node(1), TrackNodeID.node(2))
            tw.addEdge(TrackNodeID.node(2), TrackNodeID.node(3), TrackClearanceCurve.Cubic(CatalogPlanPoint(19968L, 4096L), CatalogPlanPoint(20480L, 4608L)))
            tw.addEdge(TrackNodeID.node(3), TrackNodeID.node(4))
            tw.addEdge(TrackNodeID.node(4), TrackNodeID.node(5), TrackClearanceCurve.Cubic(CatalogPlanPoint(20480L, 19968L), CatalogPlanPoint(19968L, 20480L)))
            tw.addEdge(TrackNodeID.node(5), TrackNodeID.node(6))
            tw.addEdge(TrackNodeID.node(6), TrackNodeID.node(7), TrackClearanceCurve.Cubic(CatalogPlanPoint(4608L, 20480L), CatalogPlanPoint(4096L, 19968L)))
            tw.addEdge(TrackNodeID.node(7), TrackNodeID.node(8))
            tw.addEdge(TrackNodeID.node(8), TrackNodeID.node(1), TrackClearanceCurve.Cubic(CatalogPlanPoint(4096L, 4608L), CatalogPlanPoint(4608L, 4096L)))
            val s1 = StationID(1L)
            val s2 = StationID(2L)
            val s3 = StationID(3L)
            val s4 = StationID(4L)
            tw.addPlatform(s1, TrackEdgeID.edge(1), 4096L, 8192L)
            tw.addPlatform(s2, TrackEdgeID.edge(3), 4096L, 8192L)
            tw.addPlatform(s3, TrackEdgeID.edge(5), 4096L, 8192L)
            tw.addPlatform(s4, TrackEdgeID.edge(7), 4096L, 8192L)
            val net = tw.buildRouteNetwork()
            val ringLine = LineJourneyEngine.ServiceLineSnapshot(
                id = 1L,
                stops = listOf(s1, s2, s3, s4),
                isRing = true,
                trainsInService = LineJourneyEngine.TrainsInService(4, 4, 4),
            )
            for (tc in listOf(false, true)) {
                val jw = LineJourneyEngine.WorldSnapshot(listOf(ringLine), isTrafficControlEnabled = tc)
                val (jOps, _) = makeJourneyAndCapacityOps(tw, net, jw)
                val inner = LineJourneyEngine.ringJourney(jw, 1L, EmptyRunPlatRingDirection.INNER, jOps)!!
                val outer = LineJourneyEngine.ringJourney(jw, 1L, EmptyRunPlatRingDirection.OUTER, jOps)!!
                val lay = jOps.capacityLayout(ringLine)
                val prof = if (lay.blocks.isEmpty()) null else jOps.capacityProfile(ringLine, 0, inner, lay, outer)
                out += "w-ring:$tc:in=${inner.roundTripSeconds}/${inner.roundTripMinutes}:out=${outer.roundTripSeconds}:max=${LineJourneyEngine.lineMaximumTrains(jw, 1L, ops = jOps) ?: -1}:tis=${LineJourneyEngine.lineTrainsInService(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, ops = jOps) ?: -1}:hw=${LineJourneyEngine.lineHeadway(jw, 1L, LineJourneyEngine.ServiceLevel.PEAK, ops = jOps) ?: -1L}:blocks=${swiftListString(lay.blocks.map { swiftListString(it) })}:work=${swiftListString(prof?.work.orEmpty())}"
            }
            val longDwellLine = ringLine.copy(dwellSeconds = 300L)
            val jwLong = LineJourneyEngine.WorldSnapshot(listOf(longDwellLine), isTrafficControlEnabled = true)
            val (jOpsLong, _) = makeJourneyAndCapacityOps(tw, net, jwLong)
            val innerLong = LineJourneyEngine.ringJourney(jwLong, 1L, EmptyRunPlatRingDirection.INNER, jOpsLong)!!
            out += "w-ring-dwell-quirk:dwell=${innerLong.dwellSeconds}:termDwell=${innerLong.terminalDwellSeconds}:rt=${innerLong.roundTripSeconds}"
        }

        assertEquals(225, out.size)
        assertEquals("e9b20f2ae3bdc8186fb34e6fad217602c275d143bc637af33e13d997b47545bd", sha256(out.joinToString("\n")))
    }

    // endregion

    // region 4. Targeted unit & integration tests across all 7 engines

    @Test
    fun lineAcquisitionLayStateTrackSettlingBuildingsAndNoCostsFee() {
        val b1 = LineAcquisitionEngine.PlacedBuildingSnapshot(id = 10L, demolitionCost = Money(5_000L), misbuildRefund = Money(2_000L))
        val b2 = LineAcquisitionEngine.PlacedBuildingSnapshot(id = 11L, demolitionCost = Money(3_000L), misbuildRefund = null)
        val initial = LineAcquisitionEngine.WorldSnapshot(
            now = GameTime(1_000L),
            economy = GameEconomy(Money(100_000L)),
            ruleModifiers = WorldRuleModifiers(noCosts = true),
            accounts = CompanyAccounts(mode = EconomyMode.MANAGEMENT),
            lines = listOf(LineAcquisitionEngine.LineSnapshot(id = 1L, runCount = 1)),
            placedBuildings = listOf(b1, b2),
            nextEdgeNumber = 5L,
            acquisitions = listOf(LineAcquisitionEngine.LineAcquisition.railway("thsr:MAIN", 1L, 0L, Money.ZERO, monthlyFee = Money(300_000L))),
        )
        // Throwing body keeps built state, restores unlimitedFunds, strips track assets >= 5, settles cleared b1 (-3,000).
        val result = LineAcquisitionEngine.layStateTrack(initial) { cur ->
            val a = AssetRecord(BuildingSaleAssetKind.TRACK, 5L, 0L, cur.now, Money(400L))
            LineAcquisitionEngine.BodyOutcome.Failed(
                cur.copy(
                    accounts = cur.accounts.copy(
                        assets = cur.accounts.assets + a,
                        capitalDays = listOf(BuildingSaleCapitalDay(0L, capitalSpending = Money(400L))),
                    ),
                    placedBuildings = listOf(b2),
                ),
                GameError.InvalidTrackGeometry,
            )
        }
        assertEquals(GameError.InvalidTrackGeometry, result.error)
        assertFalse(result.world.economy.unlimitedFunds)
        assertEquals(Money(97_000L), result.world.economy.balance)
        assertTrue(result.world.accounts.assets.isEmpty())
        assertEquals(Money.ZERO, result.world.accounts.capitalDays.first().capitalSpending)

        // noCosts suppresses daily line fee completely.
        val settled = LineAcquisitionEngine.settleLineFees(initial, day = 0L, time = GameTime(86_400L))
        assertEquals(initial.economy.balance, settled.economy.balance)
        assertTrue(settled.accounts.entries.isEmpty())
    }

    @Test
    fun lineRunIndexMemoCachingAuditAndDuplicateStationFallback() {
        val runs = listOf(
            LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(600L, 600L), LineRunsEngine.LineRunTime(900L, 900L))),
            LineRunsEngine.LineRun(2, 1, listOf(LineRunsEngine.LineRunTime(1_200L, 1_200L), LineRunsEngine.LineRunTime(1_500L, 1_500L))),
        )
        // Line calls at Station 1 at indices 0 and 2 (duplicate station -> fallback to full scan)
        val line = LineRunsEngine.ServiceLineSnapshot(
            id = 7L,
            stops = listOf(StationID(1L), StationID(2L), StationID(1L)),
            runs = runs,
        )
        val audit = LineRunsEngine.AnswerAudit()
        val world = LineRunsEngine.WorldSnapshot(now = GameTime(500L), audit = audit)
        val memo = LineRunsEngine.DirectionMemo()

        val firstIdx = memo.paths.runIndex(line)
        val secondIdx = memo.paths.runIndex(line)
        assertSame(firstIdx, secondIdx)
        assertEquals(listOf(0), LineRunIndexEngine.runsLeaving(0, firstIdx))

        val due1 = LineRunIndexEngine.dueRuns(world, line, memo)
        val due2 = LineRunIndexEngine.dueRuns(world, line, memo)
        assertEquals(due1, due2)
        assertEquals(1, audit.dueRunsFromTheIndex)
        assertEquals(1, audit.dueRunsKept)

        assertEquals(GameTime(900L), LineRunIndexEngine.nextRunChange(world, line, GameTime(500L), memo.paths))
        assertEquals(1, audit.runChangesFromTheIndex)

        // Duplicate station fallback finds BOTH run 0 (600) and run 1 (1200) for day 0 & day 1.
        val pending = LineRunIndexEngine.pendingRunStarts(world, line, StationID(1L), paths = memo.paths)
        assertEquals(listOf(600L, 87_000L, 1_200L, 87_600L), pending)
    }

    @Test
    fun lineRunsWorldDispatchReadyTrainHeldStartAndWaitingForRoute() {
        val s1 = StationID(1L)
        val s2 = StationID(2L)
        val run = LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(600L, 600L), LineRunsEngine.LineRunTime(900L, 900L)))
        val line = LineRunsEngine.ServiceLineSnapshot(
            id = 1L,
            stops = listOf(s1, s2),
            trains = listOf(TrainID(1L)),
            runs = listOf(run),
        )
        val pos = TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 512L)
        val train = LineRunsEngine.TrainSnapshot(
            id = TrainID(1L),
            placement = LineRunsEngine.TrainPlacement(pos),
            hasExecution = false,
            movementRate = 1024L,
        )
        val world = LineRunsEngine.WorldSnapshot(
            now = GameTime(400L),
            trains = listOf(train),
            isTrafficControlEnabled = true,
            audit = LineRunsEngine.AnswerAudit(),
        )
        val path = EmptyRunPlatPath(listOf(InterlockingTraversal(2L, InterlockingDirection.FORWARD)), null, 2048L)
        var reserveHeld = true
        val ops = object : LineRunsEngine.RunOps {
            override fun linePath(
                line: LineRunsEngine.ServiceLineSnapshot,
                from: Int,
                to: Int,
                start: TrainPosition,
                length: Long,
                routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
                lane: LineRunsEngine.RunLane?,
                paths: LineRunsEngine.PathMemo,
            ): EmptyRunPlatPath = path

            override fun turnedRound(placement: LineRunsEngine.TrainPlacement): LineRunsEngine.TrainPlacement = placement
            override fun placementAfter(placement: LineRunsEngine.TrainPlacement, path: EmptyRunPlatPath): LineRunsEngine.TrainPlacement = placement
            override fun isStopped(train: LineRunsEngine.TrainSnapshot, at: StationID): Boolean = at == s1
            override fun leaving(train: LineRunsEngine.TrainSnapshot, stop: Int, cycle: Long, paths: LineRunsEngine.PathMemo): LineRunsEngine.TrainSnapshot = train
            override fun preferredLeaving(train: LineRunsEngine.TrainSnapshot, stop: Int, cycle: Long, paths: LineRunsEngine.PathMemo): LineRunsEngine.LeavingResult =
                LineRunsEngine.LeavingResult.None
            override fun reservingDeparture(candidate: LineRunsEngine.TrainSnapshot, memo: LineRunsEngine.DirectionMemo): LineRunsEngine.ReservingStatus =
                if (reserveHeld) LineRunsEngine.ReservingStatus.HELD else LineRunsEngine.ReservingStatus.GRANTED
        }

        val memo = LineRunsEngine.DirectionMemo()
        assertNotNull(LineRunsEngine.dueRun(world, train, line, memo, ops))
        assertFalse(LineRunsEngine.dueRunHasStarted(world, train, line, memo, ops))
        assertTrue(LineRunsEngine.dueRunHasStarted(world.copy(now = GameTime(600L)), train, line, LineRunsEngine.DirectionMemo(), ops))
        assertEquals(GameTime(600L), LineRunsEngine.heldRunStart(world, line, memo, ops))
        assertFalse(LineRunsEngine.hasReadyRun(world, line, memo, ops))
        assertTrue(LineRunsEngine.hasRunWaitingForRoute(world, line, memo, ops))

        reserveHeld = false
        assertTrue(LineRunsEngine.hasReadyRun(world, line, memo, ops))
        assertFalse(LineRunsEngine.hasRunWaitingForRoute(world, line, memo, ops))
        assertEquals(0, LineRunsEngine.readyRunTrain(world, line, run, 0L, memo, ops)?.index)
        assertTrue(world.audit!!.checked >= 1)
    }

    @Test
    fun lineRoutePreferenceCorridorPlanCacheAndLegPreferencesWithMemo() {
        val s1 = StationID(1L)
        val s2 = StationID(2L)
        val s3 = StationID(3L)
        val tw = TestTrackWorld()
        tw.addNode(0L, 0L)
        tw.addNode(4096L, 0L)
        tw.addNode(8192L, 0L)
        tw.addEdge(TrackNodeID.node(1), TrackNodeID.node(2))
        tw.addEdge(TrackNodeID.node(2), TrackNodeID.node(3))
        tw.addPlatform(s1, TrackEdgeID.edge(1), 512L, 1536L)
        val p2 = tw.addPlatform(s2, TrackEdgeID.edge(1), 2560L, 3584L)
        val p3 = tw.addPlatform(s3, TrackEdgeID.edge(2), 2048L, 3072L)
        val net = tw.buildRouteNetwork()
        val ops = tw.makeRoutingOps(net)
        val pref12Local = LineRoutePreferenceEngine.LineRoutePreference(0, 1, platform = p2, lane = LineRunsEngine.RunLane.LOCAL)
        val pref23Shared = LineRoutePreferenceEngine.LineRoutePreference(1, 2, platform = p3)
        val runLocal = LineRunsEngine.LineRun(
            0,
            2,
            listOf(
                LineRunsEngine.LineRunTime(600L, 600L),
                LineRunsEngine.LineRunTime(700L, 760L),
                LineRunsEngine.LineRunTime(900L, 900L),
            ),
            lane = LineRunsEngine.RunLane.LOCAL,
        )
        val line = LineRoutePreferenceEngine.ServiceLineSnapshot(
            id = 1L,
            stops = listOf(s1, s2, s3),
            routePreferences = listOf(pref12Local, pref23Shared),
            trains = listOf(TrainID(1L), TrainID(2L)),
            runs = listOf(runLocal),
        )
        val train = LineRoutePreferenceEngine.TrainSnapshot(
            id = TrainID(1L),
            timetable = listOf(
                ScheduledStop(s1, GameTime(600L), GameTime(600L)),
                ScheduledStop(s2, GameTime(700L), GameTime(760L)),
                ScheduledStop(s3, GameTime(900L), GameTime(900L)),
            ),
        )
        val audit = LineRunsEngine.AnswerAudit()
        val world = LineRoutePreferenceEngine.WorldSnapshot(network = net, lines = listOf(line), audit = audit)
        val paths = LineRoutePreferenceEngine.PathMemo()
        assertTrue(LineRoutePreferenceEngine.hasRoutePreferences(world, train, paths.trainLines))
        assertEquals(pref12Local, LineRoutePreferenceEngine.routePreference(world, train, 0, 1, paths))
        assertEquals(listOf(pref12Local, pref23Shared, null), LineRoutePreferenceEngine.legRoutePreferences(world, train, line, paths))
        assertEquals(2, audit.lanesFromTheIndex)

        // Corridor sharing & TrafficPlan caching
        val b1 = EmptyRunPlatBerth(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 1536L)
        val b2 = EmptyRunPlatBerth(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 3584L)
        val svc1 = LineRoutePreferenceEngine.TrafficService(
            train,
            listOf(
                LineRoutePreferenceEngine.TrafficPoint(s1, 0, true, b1),
                LineRoutePreferenceEngine.TrafficPoint(s2, 1, true, b2),
            ),
        )
        val svc2 = LineRoutePreferenceEngine.TrafficService(
            train.copy(id = TrainID(2L)),
            svc1.points,
        )
        val plan = LineRoutePreferenceEngine.TrafficPlan(listOf(svc1, svc2))
        assertTrue(LineRoutePreferenceEngine.preferredTrafficSharesCorridor(world, plan, 0, 0, 1, 1, 0, 1, ops))
        assertEquals(2, plan.corridors.size)
        assertEquals(1, plan.corridorSpecs.size)
    }

    @Test
    fun lineJourneySwitchbackTurnbackAndDeadheadTrip() {
        // Switchback at intermediate station B under traffic control:
        // Edge 1 (A -> B), Edge 2 (C -> B) both entering B from the same end so continuing B -> C requires reversing at B.
        val sA = StationID(1L)
        val sB = StationID(2L)
        val sC = StationID(3L)
        val pAB = EmptyRunPlatPath(listOf(InterlockingTraversal(1L, InterlockingDirection.FORWARD)), null, 1024L)
        val pBC = EmptyRunPlatPath(listOf(InterlockingTraversal(2L, InterlockingDirection.BACKWARD)), null, 1024L)
        val pCB = EmptyRunPlatPath(listOf(InterlockingTraversal(2L, InterlockingDirection.FORWARD)), null, 1024L)
        val pBA = EmptyRunPlatPath(listOf(InterlockingTraversal(1L, InterlockingDirection.BACKWARD)), null, 1024L)
        val line = LineJourneyEngine.ServiceLineSnapshot(1L, listOf(sA, sB, sC))
        val world = LineJourneyEngine.WorldSnapshot(listOf(line), isTrafficControlEnabled = true)
        val ops = object : LineJourneyEngine.JourneyOps {
            override fun berths(of: StationID, length: Long): List<EmptyRunPlatBerth> = listOf(
                EmptyRunPlatBerth(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 0L),
            )

            override fun linePath(
                line: LineJourneyEngine.ServiceLineSnapshot,
                from: Int,
                to: Int,
                start: TrainPosition,
                length: Long,
                routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
            ): EmptyRunPlatPath? {
                val dir = (start as TrainPosition.OnEdge).traversal.direction
                return when (from to to) {
                    0 to 1 -> if (dir == InterlockingDirection.FORWARD) pAB else null
                    1 to 2 -> if (dir == InterlockingDirection.BACKWARD) pBC else null // needs turnback at B!
                    2 to 1 -> if (dir == InterlockingDirection.FORWARD) pCB else null
                    1 to 0 -> if (dir == InterlockingDirection.BACKWARD) pBA else null // needs turnback at B!
                    else -> null
                }
            }

            override fun matchedRoutes(
                journey: LineJourneyEngine.LineJourney,
                routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
                start: LineRunsEngine.TrainPlacement,
            ): Int = 0

            override fun turnedRound(placement: LineRunsEngine.TrainPlacement): LineRunsEngine.TrainPlacement {
                val on = placement.position as TrainPosition.OnEdge
                val revDir = if (on.traversal.direction == InterlockingDirection.FORWARD) {
                    InterlockingDirection.BACKWARD
                } else {
                    InterlockingDirection.FORWARD
                }
                return placement.copy(position = TrainPosition.OnEdge(InterlockingTraversal(on.traversal.edge, revDir), on.offset))
            }

            override fun placementAfter(
                placement: LineRunsEngine.TrainPlacement,
                path: EmptyRunPlatPath,
            ): LineRunsEngine.TrainPlacement {
                val nextTrav = path.traversals.last()
                val arrivalDir = when (path) {
                    pAB -> InterlockingDirection.FORWARD
                    pBC -> InterlockingDirection.BACKWARD
                    pCB -> InterlockingDirection.FORWARD
                    else -> InterlockingDirection.BACKWARD
                }
                return placement.copy(position = TrainPosition.OnEdge(InterlockingTraversal(nextTrav.edge, arrivalDir), 0L))
            }

            override fun emptyRun(
                line: LineJourneyEngine.ServiceLineSnapshot,
                train: LineJourneyEngine.TrainSnapshot,
                targets: List<StationID>,
            ): LineJourneyEngine.LineTrip = LineJourneyEngine.LineTrip(
                turnsFirst = false,
                journey = LineJourneyEngine.LineJourney(
                    TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 0L),
                    emptyList(),
                    0L,
                ),
                deadhead = LineJourneyEngine.DeadheadRun(sB, targets.first(), 90L),
            )
        }

        val journey = LineJourneyEngine.lineJourney(world, 1L, ops = ops)!!
        assertEquals(listOf(1, 3), journey.intermediateTurnbacks)
        val tt = LineJourneyEngine.LineTrip(false, journey).timetable(line.stops, GameTime(1_000L))!!
        assertEquals(listOf(false, true, true, true, true), tt.map { it.reverses })

        val train = LineJourneyEngine.TrainSnapshot(TrainID(1L), LineRunsEngine.TrainPlacement(journey.start))
        assertNotNull(LineJourneyEngine.deadheadTrip(line, 0, train, toFirstCallOnly = false, ops = ops))
        assertNull(LineJourneyEngine.deadheadTrip(line.copy(isRing = true), 0, train, toFirstCallOnly = false, ops = ops))
        assertNotNull(LineJourneyEngine.deadheadTrip(line.copy(isRing = true), 0, train, toFirstCallOnly = true, ops = ops))

        val fromFirst = LineJourneyEngine.trip(world, line, 0, train, LineJourneyEngine.TripStart.First, ops)!!
        assertFalse(fromFirst.turnsFirst)
        assertEquals(0, fromFirst.journey.legs.first().from)
        val fromLast = LineJourneyEngine.trip(world, line, 0, train, LineJourneyEngine.TripStart.Last, ops)!!
        assertEquals(2, fromLast.journey.legs.first().from)
    }

    @Test
    fun lineRunsRingFacingAndPreferredDeparture() {
        val s1 = StationID(1L)
        val s2 = StationID(2L)
        val s3 = StationID(3L)
        val ringLine = LineRunsEngine.ServiceLineSnapshot(
            id = 2L,
            stops = listOf(s1, s2, s3),
            isRing = true,
            trains = listOf(TrainID(1L)),
            runs = listOf(
                LineRunsEngine.LineRun(
                    from = 0,
                    to = 0,
                    times = listOf(
                        LineRunsEngine.LineRunTime(600L, 600L),
                        LineRunsEngine.LineRunTime(720L, 720L),
                        LineRunsEngine.LineRunTime(840L, 840L),
                        LineRunsEngine.LineRunTime(960L, 960L),
                    ),
                    way = EmptyRunPlatRingDirection.INNER,
                ),
            ),
        )
        val fwd = LineRunsEngine.TrainPlacement(TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 512L))
        val rev = LineRunsEngine.TrainPlacement(TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.BACKWARD), 512L))
        val shortPath = EmptyRunPlatPath(listOf(InterlockingTraversal(2L, InterlockingDirection.FORWARD)), null, 1024L)
        val longPath = EmptyRunPlatPath(listOf(InterlockingTraversal(3L, InterlockingDirection.FORWARD)), null, 4096L)
        val train = LineRunsEngine.TrainSnapshot(id = TrainID(1L), placement = rev, movementRate = 1024L)
        val prefTrain = train.copy(movementRate = 2048L)
        val ops = object : LineRunsEngine.RunOps {
            override fun linePath(
                line: LineRunsEngine.ServiceLineSnapshot,
                from: Int,
                to: Int,
                start: TrainPosition,
                length: Long,
                routes: List<LineRoutePreferenceEngine.LineRoutePreference>,
                lane: LineRunsEngine.RunLane?,
                paths: LineRunsEngine.PathMemo,
            ): EmptyRunPlatPath {
                val isFwd = (start as TrainPosition.OnEdge).traversal.direction == InterlockingDirection.FORWARD
                val goingInner = (to == (from + 1) % 3)
                return if (isFwd == goingInner) shortPath else longPath
            }

            override fun turnedRound(placement: LineRunsEngine.TrainPlacement): LineRunsEngine.TrainPlacement =
                if (placement == fwd) rev else fwd

            override fun placementAfter(placement: LineRunsEngine.TrainPlacement, path: EmptyRunPlatPath): LineRunsEngine.TrainPlacement = placement
            override fun isStopped(train: LineRunsEngine.TrainSnapshot, at: StationID): Boolean = at == s1
            override fun preferredLeaving(
                train: LineRunsEngine.TrainSnapshot,
                stop: Int,
                cycle: Long,
                paths: LineRunsEngine.PathMemo,
            ): LineRunsEngine.LeavingResult = LineRunsEngine.LeavingResult.SetsOff(prefTrain)
        }
        assertTrue(LineRunsEngine.facesRingWay(ringLine, fwd, EmptyRunPlatRingDirection.INNER, 0, ops = ops))
        assertFalse(LineRunsEngine.facesRingWay(ringLine, rev, EmptyRunPlatRingDirection.INNER, 0, ops = ops))
        val world = LineRunsEngine.WorldSnapshot(now = GameTime(500L), trains = listOf(train), isTrafficControlEnabled = true)
        val runTrip = LineRunsEngine.runTrip(world, ringLine, ringLine.runs[0], train, ops)!!
        assertTrue(runTrip.turnsFirst)
        assertEquals(prefTrain, LineRunsEngine.dueRunPreferredDeparture(world, train, ringLine, ops = ops))
    }

    @Test
    fun lineRoutePreferenceFlexDispatchOrderAndPreferredGoingOn() {
        val s1 = StationID(1L)
        val s2 = StationID(2L)
        val s3 = StationID(3L)
        val tw = TestTrackWorld()
        tw.addNode(0L, 0L)
        tw.addNode(4096L, 0L)
        tw.addNode(8192L, 0L)
        tw.addEdge(TrackNodeID.node(1), TrackNodeID.node(2))
        tw.addEdge(TrackNodeID.node(2), TrackNodeID.node(3))
        tw.addPlatform(s1, TrackEdgeID.edge(1), 512L, 1536L)
        val p2 = tw.addPlatform(s2, TrackEdgeID.edge(1), 2560L, 3584L)
        val p3 = tw.addPlatform(s3, TrackEdgeID.edge(2), 2048L, 3072L)
        val net = tw.buildRouteNetwork()
        val baseOps = tw.makeRoutingOps(net)
        val pref12 = LineRoutePreferenceEngine.LineRoutePreference(
            0,
            1,
            tracks = listOf(TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD)),
            platform = p2,
        )
        val pref23 = LineRoutePreferenceEngine.LineRoutePreference(1, 2, platform = p3)
        val line = LineRoutePreferenceEngine.ServiceLineSnapshot(
            id = 1L,
            stops = listOf(s1, s2, s3),
            routePreferences = listOf(pref12, pref23),
            trains = listOf(TrainID(1L)),
        )
        // Reverse-order timetable starting from last call (flexDispatch = true)
        val startPlace = LineRunsEngine.TrainPlacement(TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 1536L))
        val revTrain = LineRoutePreferenceEngine.TrainSnapshot(
            id = TrainID(1L),
            placement = startPlace,
            timetable = listOf(
                ScheduledStop(s3, GameTime(0L), GameTime(60L)),
                ScheduledStop(s2, GameTime(120L), GameTime(180L)),
                ScheduledStop(s1, GameTime(240L), GameTime(300L), reverses = true),
                ScheduledStop(s2, GameTime(360L), GameTime(420L)),
                ScheduledStop(s3, GameTime(480L), GameTime(480L)),
            ),
            travellingToStop = 3,
        )
        val worldNoFlex = LineRoutePreferenceEngine.WorldSnapshot(net, listOf(line), flexDispatch = false)
        assertFalse(LineRoutePreferenceEngine.hasRoutePreferences(worldNoFlex, revTrain))
        val worldFlex = worldNoFlex.copy(flexDispatch = true)
        assertTrue(LineRoutePreferenceEngine.hasRoutePreferences(worldFlex, revTrain))
        assertEquals(pref12, LineRoutePreferenceEngine.routePreference(worldFlex, revTrain, 2, 3))
        assertEquals(pref23, LineRoutePreferenceEngine.routePreference(worldFlex, revTrain, 3, 4))

        val goingOnOps = object : LineRoutePreferenceEngine.RoutingOps by baseOps {
            override fun isAtPassingPlace(train: LineRoutePreferenceEngine.TrainSnapshot): Boolean = true
            override fun passingContinuation(
                from: LineRunsEngine.TrainPlacement,
                to: StationID,
            ): LineRoutePreferenceEngine.PassingContinuation =
                LineRoutePreferenceEngine.PassingContinuation(from, EmptyRunPlatPath(emptyList(), 3584L, 2048L))
        }
        assertNotNull(LineRoutePreferenceEngine.preferredGoingOn(worldFlex, revTrain, goingOnOps))
        val planned = LineRoutePreferenceEngine.plannedPath(worldFlex, revTrain, startPlace.position, 2, 3, goingOnOps)
        assertEquals(2048L, planned?.distance)
    }

    // endregion
}

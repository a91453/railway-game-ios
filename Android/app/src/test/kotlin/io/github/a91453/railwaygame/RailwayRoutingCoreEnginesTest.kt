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
 * Decision 2193: Android 1:1 ports of 4 core `Sources/GameCore/Railway/`
 * network and routing pure-rule engines:
 *
 * 1. `RailwayNetwork.swift` -> [RailwayNetworkEngine]
 * 2. `RouteResources.swift` -> [RouteResourcesEngine]
 * 3. `RouteFollowing.swift` -> [RouteFollowingEngine]
 * 4. `RouteNeeds.swift` -> [RouteNeedsEngine]
 *
 * Includes Swift source SHA-256 locks for all 4 files, constant parity checks,
 * zero-float / JDK-17 API & top-level symbol-isolation guard, 4 seeded Swift
 * 6.4.4 golden sweeps against unmodified `GameCore` (exact line counts and
 * SHA-256), real `SaveFixtures/` network round-trips, verified Swift quirk
 * parity tests, and dedicated unit tests for all departure/cut-off/memo rules.
 */
class RailwayRoutingCoreEnginesTest {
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

    private fun encodeSorted(value: MultiRegionEncodable): String =
        MultiRegionJson.encode(value).replace("\\/", "/")

    private fun decodeNetworkOk(raw: String): String = try {
        RailwayNetworkEngine.RailwayNetwork.fromJson(raw)
        "OK"
    } catch (_: Exception) {
        "ERR"
    }

    private class SplitMix64(private var state: ULong) {
        fun nextU64(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun nextInt(bound: Int): Int = (nextU64() % bound.toULong()).toInt()
        fun nextLong(bound: Long): Long = (nextU64() % bound.toULong()).toLong()
        fun nextBool(): Boolean = (nextU64() and 1uL) == 1uL
    }

    private fun fmtRes(r: TrackResource): String = when (r) {
        is TrackResource.Node -> "N${r.node.networkNumber ?: 0L}"
        is TrackResource.Span -> "S${r.span.edge.networkNumber ?: 0L}:${r.span.start}-${r.span.end}"
    }

    private fun fmtResList(rs: List<TrackResource>): String = rs.joinToString(",") { fmtRes(it) }

    private fun fmtResSorted(rs: Iterable<TrackResource>): String =
        rs.toSet().sorted().joinToString(",") { fmtRes(it) }

    private fun fmtSpan(s: TrackSpan): String = "${s.edge.networkNumber ?: 0L}:${s.start}-${s.end}"

    private fun fmtTrav(t: TrackTraversal): String =
        "${t.edge.networkNumber ?: 0L}${if (t.direction == TrackEdgeDirection.FORWARD) "+" else "-"}"

    private fun fmtStretch(s: RouteResourcesEngine.TrackStretch): String =
        "${fmtTrav(s.traversal)}[${s.from}..${s.to}]"

    private fun fmtFouling(f: Map<TrackSpan, Set<TrackSpan>>): String =
        f.keys.sorted().joinToString(";") { k ->
            "${fmtSpan(k)}=>[${f.getValue(k).sorted().joinToString(",") { fmtSpan(it) }}]"
        }

    private fun fmtClosure(c: RailwayNetworkEngine.Closure): String = when (c) {
        RailwayNetworkEngine.Closure.OPEN -> "open"
        RailwayNetworkEngine.Closure.CLOSING -> "closing"
        RailwayNetworkEngine.Closure.CLOSED -> "closed"
    }

    private fun buildRoutingNetwork(): RailwayNetworkEngine.RailwayNetwork {
        val net = RailwayNetworkEngine.RailwayNetwork()
        val ox = 50_000L
        val oy = 50_000L
        val n1 = net.addNode(WorldCoordinate(ox + 0L, oy + 0L, 0L), next = 2L)
        val n2 = net.addNode(WorldCoordinate(ox + 3000L, oy + 0L, 0L), next = 3L)
        val n3 = net.addNode(WorldCoordinate(ox + 6000L, oy + 0L, 0L), next = 4L)
        val n4 = net.addNode(WorldCoordinate(ox + 9000L, oy + 0L, 0L), next = 5L)
        val n5 = net.addNode(WorldCoordinate(ox + 12000L, oy + 0L, 0L), next = 6L)
        val n6 = net.addNode(WorldCoordinate(ox + 6000L, oy + 150L, 0L), next = 7L)
        val n7 = net.addNode(WorldCoordinate(ox + 9000L, oy + 150L, 0L), next = 8L)
        val n8 = net.addNode(WorldCoordinate(ox - 4000L, oy + 0L, 0L), next = 9L)
        val n9 = net.addNode(WorldCoordinate(ox + 212_000L, oy - 3000L, 0L), next = 10L)
        val n10 = net.addNode(WorldCoordinate(ox + 212_000L, oy + 3000L, 0L), next = 11L)
        val n11 = net.addNode(WorldCoordinate(ox + 212_000L, oy + 0L, 0L), next = 12L)
        val n12 = net.addNode(WorldCoordinate(ox + 412_000L, oy + 0L, 0L), next = 13L)

        fun addE(a: TrackNodeID, b: TrackNodeID, next: Long): TrackEdgeID {
            val g = TrackGeometry.of(net.node(a)!!.position, net.node(b)!!.position, TrackClearanceCurve.Straight, TrackProfile.UNIFORM)!!
            return net.addEdge(
                from = a,
                to = b,
                curve = TrackClearanceCurve.Straight,
                profile = TrackProfile.UNIFORM,
                structure = TrackProfileStructure.SURFACE,
                geometry = g,
                next = next,
            )
        }
        val e1 = addE(n1, n2, next = 2L)
        addE(n2, n3, next = 3L)
        addE(n3, n4, next = 4L)
        val e4 = addE(n4, n5, next = 5L)
        addE(n2, n6, next = 6L)
        addE(n6, n7, next = 7L)
        val e7 = addE(n7, n5, next = 8L)
        val e8 = addE(n8, n1, next = 9L)
        addE(n9, n11, next = 10L)
        addE(n11, n10, next = 11L)
        addE(n5, n11, next = 12L)
        val e12 = addE(n11, n12, next = 13L)

        net.addPlatform(TrackPlatform(station = 1L, edge = e8, start = 1000L, end = 3000L))
        net.addPlatform(TrackPlatform(station = 2L, edge = e1, start = 500L, end = 2000L))
        net.addPlatform(TrackPlatform(station = 3L, edge = e4, start = 500L, end = 2000L))
        net.addPlatform(TrackPlatform(station = 3L, edge = e7, start = 500L, end = 2000L))
        net.addPlatform(TrackPlatform(station = 4L, edge = e12, start = 195_000L, end = 199_000L))
        return net
    }

    private fun makeWorld(
        network: RailwayNetworkEngine.RailwayNetwork,
        trains: List<Train> = emptyList(),
        trafficControl: Boolean = true,
        blockSections: Boolean = false,
        now: Long = 0L,
        stationCount: Int = 4,
    ): RouteNeedsEngine.World = RouteNeedsEngine.World(
        network = network,
        trains = trains,
        stations = (1..stationCount).associate { StationID(it.toLong()) to false },
        isTrafficControlEnabled = trafficControl,
        blockSections = blockSections,
        clockNow = GameTime(now),
    )

    // region 1. Source locks, constants, zero-float / JDK 17 & symbol-isolation guards

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "RailwayNetwork.swift" to "9243203a712a2107d5ec92b91cf2760daf2d29e5a70da95c014eb5c8c3d0ad38",
            "RouteFollowing.swift" to "a86156414adcebcc9d26f0f63e28ceef427c155de1a33351178276003bacf42d",
            "RouteNeeds.swift" to "b925c17bb39d2ee249fb6aa984fd069abc1ad09a5e640b07aa25f451fd86fe11",
            "RouteResources.swift" to "d3681f65d88ab1e7584f71141f866c7d1226e84fa26b97625b955df307543b9c",
        )
        assertEquals(4, locks.size)
        for ((file, expected) in locks) {
            val bare = swift("Railway/$file").replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals(
                "$file changed: update Kotlin port first, then refresh lock",
                expected,
                sha256(bare),
            )
        }
    }

    @Test
    fun constantsMatchSwiftSources() {
        fun intConst(file: String, name: String): Long {
            val match = checkNotNull(
                Regex("""static let $name(?:: Int64)? = ([\d_]+)""").find(swift(file)),
            ) { "$name in $file" }
            return match.groupValues[1].replace("_", "").toLong()
        }

        val heightRangeMatch = checkNotNull(
            Regex("""static let heightRange: ClosedRange<Int64> = (-?[\d_]+)\.\.\.(-?[\d_]+)""")
                .find(swift("Railway/RailwayNetwork.swift")),
        )
        assertEquals(
            heightRangeMatch.groupValues[1].replace("_", "").toLong()..
                heightRangeMatch.groupValues[2].replace("_", "").toLong(),
            RailwayNetworkEngine.HEIGHT_RANGE,
        )
        assertEquals(intConst("Railway/RailwayNetwork.swift", "junctionZone"), RailwayNetworkEngine.JUNCTION_ZONE)
        assertEquals(intConst("Railway/RailwayNetwork.swift", "trackSpacing"), RailwayNetworkEngine.TRACK_SPACING)
        assertEquals(intConst("Railway/RailwayNetwork.swift", "partingReach"), RailwayNetworkEngine.PARTING_REACH)
        assertEquals(intConst("Railway/RailwayNetwork.swift", "spanLength"), RailwayNetworkEngine.SPAN_LENGTH)
        assertEquals(intConst("Geometry/TrackFouling.swift", "foulingLength"), RailwayNetworkEngine.FOULING_LENGTH)
        assertEquals(intConst("Railway/RouteFollowing.swift", "followingGap"), RouteFollowingEngine.FOLLOWING_GAP)
        assertEquals(intConst("Railway/ApproachLocking.swift", "throatReach"), RouteFollowingEngine.THROAT_REACH)
        assertEquals(intConst("Railway/ApproachLocking.swift", "approachReach"), RouteNeedsEngine.APPROACH_REACH)
        assertEquals(intConst("Railway/ApproachLocking.swift", "approachHold"), RouteNeedsEngine.CROSSING_SHARED_TRACK)
        assertEquals(intConst("Railway/BlockSections.swift", "blockLength"), RouteFollowingEngine.BLOCK_LENGTH)
        assertEquals(intConst("Railway/RouteNeeds.swift", "detourAllowance"), RouteNeedsEngine.DETOUR_ALLOWANCE)
    }

    @Test
    fun enginesArePureIntegerJdk17DeterministicAndSingleTopLevelObject() {
        val engineFiles = mapOf(
            "RailwayNetworkEngine.kt" to "RailwayNetworkEngine",
            "RouteResourcesEngine.kt" to "RouteResourcesEngine",
            "RouteFollowingEngine.kt" to "RouteFollowingEngine",
            "RouteNeedsEngine.kt" to "RouteNeedsEngine",
        )
        val forbidden = Regex("""\b(Double|Float|BreakIterator)\b|java\.time""")
        val topLevelDecl = Regex(
            """^(?:(?:internal|public|private)\s+)?(?:data\s+|sealed\s+|enum\s+|value\s+|abstract\s+)?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        for ((file, expectedObject) in engineFiles) {
            val src = StringsAndWiringTestSources
                .repositoryFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/$file")
                .readText()
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "")
                .replace(Regex("//.*"), "")
            val hit = forbidden.find(src)
            assertNull("$file must not use floating point, BreakIterator or java.time (found ${hit?.value})", hit)
            val topLevelNames = topLevelDecl.findAll(src).map { it.groupValues[1] }.toList()
            assertEquals(
                "$file must only declare top-level object $expectedObject to prevent collisions",
                listOf(expectedObject),
                topLevelNames,
            )
        }
    }

    // endregion

    // region 2. Swift 6.4.4 Golden Sweeps (unmodified GameCore)

    @Test
    fun swiftGoldenSweep1RailwayNetwork() {
        val lines = mutableListOf<String>()
        val rng = SplitMix64(2193_01uL)

        // 1a. RailwayNetworkEngine.index
        val extremeArrays = listOf(
            longArrayOf(),
            longArrayOf(1L),
            longArrayOf(Long.MIN_VALUE, 0L, Long.MAX_VALUE),
            longArrayOf(Long.MIN_VALUE, Long.MIN_VALUE + 1L, Long.MIN_VALUE + 5L, 100L, Long.MAX_VALUE - 2L, Long.MAX_VALUE),
            longArrayOf(-100L, -50L, -1L, 0L, 1L, 2L, 1000L),
            longArrayOf(5L, 6L, 7L, 8L, 9L, 10L, 11L, 12L),
            longArrayOf(1L, 3L, 10L, 11L, 12L, 50L, 51L, 99L, 100L, 1000L),
        )
        val extremeTargets = longArrayOf(
            Long.MIN_VALUE, Long.MIN_VALUE + 1L, Long.MIN_VALUE + 2L,
            -100L, -50L, -2L, -1L, 0L, 1L, 2L, 3L, 5L, 8L, 10L, 12L, 13L,
            50L, 100L, 999L, 1000L, Long.MAX_VALUE - 2L, Long.MAX_VALUE - 1L, Long.MAX_VALUE,
        )
        for ((ai, arr) in extremeArrays.withIndex()) {
            val res = extremeTargets.joinToString(",") { target ->
                RailwayNetworkEngine.index(target, arr.size) { arr[it] }?.toString() ?: "nil"
            }
            lines += "IDX_EXT|$ai|$res"
        }
        for (i in 0 until 400) {
            val n = rng.nextInt(40)
            val arr = LongArray(n)
            var cur = rng.nextInt(20) + 1
            for (k in 0 until n) {
                arr[k] = cur.toLong()
                cur += 1 + if (rng.nextInt(4) == 0) rng.nextInt(12) else 0
            }
            val res = mutableListOf<String>()
            repeat(5) {
                val target = if (arr.isNotEmpty() && rng.nextBool()) {
                    arr[rng.nextInt(arr.size)]
                } else {
                    (rng.nextInt(maxOf(1, cur + 10)) - 2).toLong()
                }
                val idx = RailwayNetworkEngine.index(target, arr.size) { arr[it] }
                res += "$target=${idx?.toString() ?: "nil"}"
            }
            lines += "IDX|$i|${res.joinToString(",")}"
        }

        // 1b. RailwayNetworkEngine.spans
        val fixedLengths = longArrayOf(
            1L, 2L, 3L, 511L, 512L, 1023L, 1024L, 1025L, 2047L, 2048L, 2049L, 3072L, 10_000L, 96_000L, 128_000L,
        )
        for (len in fixedLengths) {
            val sp = RailwayNetworkEngine.spans(TrackEdgeID.edge(7), len)
            lines += "SPANS_F|$len|n=${sp.size}|first=${fmtSpan(sp.first())}|last=${fmtSpan(sp.last())}"
        }
        for (i in 0 until 100) {
            val len = 1L + rng.nextLong(50_000L)
            val sp = RailwayNetworkEngine.spans(TrackEdgeID.edge(1 + (i % 5)), len)
            lines += "SPANS_R|$i|$len|n=${sp.size}|${sp.take(3).joinToString(",") { fmtSpan(it) }}|${fmtSpan(sp.last())}"
        }

        // 1c. Full RailwayNetwork mutation + fouling + deferral + closure + JSON round-trip
        run {
            val net = RailwayNetworkEngine.RailwayNetwork()
            val n1 = net.addNode(WorldCoordinate(0L, 0L, 0L), next = 2L)
            val n2 = net.addNode(WorldCoordinate(4000L, 0L, 0L), next = 3L)
            val n3 = net.addNode(WorldCoordinate(8000L, 0L, 0L), next = 4L)
            val n4 = net.addNode(WorldCoordinate(8000L, 200L, 0L), next = 5L)
            val n5 = net.addNode(WorldCoordinate(0L, 200L, 0L), next = 6L)
            val n6 = net.addNode(WorldCoordinate(4000L, 200L, 0L), next = 7L)
            val n7 = net.addNode(WorldCoordinate(12000L, 0L, 0L), next = 8L)
            val n8 = net.addNode(WorldCoordinate(16000L, 0L, 0L), next = 9L)
            val n9 = net.addNode(WorldCoordinate(12000L, -4000L, 0L), next = 10L)
            val n10 = net.addNode(WorldCoordinate(12000L, 4000L, 0L), next = 11L)
            val n11 = net.addNode(WorldCoordinate(0L, 10000L, 0L), next = 12L)
            val n12 = net.addNode(WorldCoordinate(3000L, 10000L, 0L), next = 13L)

            fun addStraight(
                a: TrackNodeID,
                b: TrackNodeID,
                structure: TrackProfileStructure = TrackProfileStructure.SURFACE,
                sections: List<TrackEdgeSection> = emptyList(),
                mountain: Boolean = false,
                system: TrackSystem = TrackSystem.CONVENTIONAL,
                gauge: TrackGauge = TrackGauge.DEFAULT,
                next: Long,
            ): TrackEdgeID {
                val g = TrackGeometry.of(net.node(a)!!.position, net.node(b)!!.position, TrackClearanceCurve.Straight, TrackProfile.UNIFORM)!!
                return net.addEdge(a, b, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, structure, sections, mountain, system, gauge, g, next)
            }

            val e1 = addStraight(n1, n2, structure = TrackProfileStructure.SURFACE, gauge = TrackGauge.STANDARD, next = 2L)
            val e2 = addStraight(n2, n3, structure = TrackProfileStructure.TUNNEL, gauge = TrackGauge.STANDARD, next = 3L)
            val e3 = addStraight(n2, n4, structure = TrackProfileStructure.ELEVATED, gauge = TrackGauge.STANDARD, next = 4L)
            val e4 = addStraight(
                n5,
                n6,
                structure = TrackProfileStructure.AUTOMATIC,
                sections = listOf(TrackEdgeSection(TrackSectionKind.SURFACE, 2), TrackEdgeSection(TrackSectionKind.TUNNEL, 2)),
                gauge = TrackGauge.STANDARD,
                next = 5L,
            )
            val c5 = TrackClearanceCurve.Cubic(CatalogPlanPoint(9300L, 0L), CatalogPlanPoint(10700L, 0L))
            val g5 = TrackGeometry.of(net.node(n3)!!.position, net.node(n7)!!.position, c5, TrackProfile.UNIFORM)!!
            val e5 = net.addEdge(n3, n7, c5, TrackProfile.UNIFORM, TrackProfileStructure.BRIDGE, mountain = true, gauge = TrackGauge.CAPE, geometry = g5, next = 6L)
            val e6 = addStraight(n7, n8, next = 7L)
            addStraight(n9, n7, next = 8L)
            addStraight(n7, n10, next = 9L)
            val e9 = addStraight(n11, n12, system = TrackSystem.MAGLEV, gauge = TrackGauge.SHINKANSEN, next = 10L)

            val e5Lim = net.edge(e5)!!.speedLimits.joinToString(",") { "${it.start}-${it.end}@${it.speed}" }
            val e9Lim = net.edge(e9)!!.speedLimits.joinToString(",") { "${it.start}-${it.end}@${it.speed}" }
            lines += "NET_A_INIT|pristine=${net.isPristine}|nodes=${net.nodes.size}|edges=${net.edges.size}|e9g=${net.edge(e9)!!.gauge.code}|e5len=${net.edge(e5)!!.length}|e5lim=$e5Lim|e9lim=$e9Lim"
            for (n in net.nodes) {
                val endsStr = n.ends.joinToString(";") { end ->
                    "${end.edge.networkNumber ?: 0L}:[${end.exits.joinToString(",") { "${it.networkNumber ?: 0L}" }}]"
                }
                val sys = net.system(n.id)?.let { "${it.system.rawValue}@${it.edge.networkNumber ?: 0L}" } ?: "nil"
                val gg = net.gauge(n.id)?.code ?: "nil"
                lines += "NET_A_NODE|${n.id.networkNumber ?: 0L}|portal=${net.isTunnelPortal(n.id)}|sys=$sys|g=$gg|ends=$endsStr"
            }
            lines += "NET_A_FOUL|${fmtFouling(net.foulingSpans)}"
            lines += "NET_A_FOUL_EQ=${net.foulingSpans == net.workOutFouling()}"

            net.addPlatform(TrackPlatform(1L, e1, 500L, 2500L))
            net.addPlatform(TrackPlatform(2L, e1, 2600L, 3600L))
            net.addPlatform(TrackPlatform(1L, e4, 300L, 1800L))
            lines += "NET_A_PLAT1|e1spans=${net.spans(e1, net.edge(e1)!!.length).joinToString(",") { fmtSpan(it) }}|st1=${net.platformsOf(StationID(1L)).size}|foulEq=${net.foulingSpans == net.workOutFouling()}|foul=${fmtFouling(net.foulingSpans)}"
            net.replacePlatform(0, TrackPlatform(1L, e1, 400L, 2400L))
            lines += "NET_A_PLAT2|e1spans=${net.spans(e1, net.edge(e1)!!.length).joinToString(",") { fmtSpan(it) }}|foulEq=${net.foulingSpans == net.workOutFouling()}"
            net.removePlatform(1)
            lines += "NET_A_PLAT3|plats=${net.platforms.size}|foulEq=${net.foulingSpans == net.workOutFouling()}"

            net.setClosure(e3, RailwayNetworkEngine.Closure.CLOSING)
            net.setClosure(e2, RailwayNetworkEngine.Closure.CLOSED)
            net.setClosure(e1, RailwayNetworkEngine.Closure.CLOSED)
            net.setClosure(e1, RailwayNetworkEngine.Closure.OPEN)
            net.exemptFromSpacing(listOf(TrackEdgePair.of(e1.number, e4.number), TrackEdgePair.of(e2.number, e3.number)))
            lines += "NET_A_CLOS|c1=${fmtClosure(net.closure(e1))}|c2=${fmtClosure(net.closure(e2))}|c3=${fmtClosure(net.closure(e3))}|closed=${net.closedEdges.map { it.networkNumber ?: 0L }}|closing=${net.closingEdges.map { it.networkNumber ?: 0L }}"

            net.beginDeferringFouling()
            net.beginDeferringFouling()
            val n13 = net.addNode(WorldCoordinate(4000L, 180L, 0L), next = 14L)
            val n14 = net.addNode(WorldCoordinate(8000L, 180L, 0L), next = 15L)
            val e10 = addStraight(n13, n14, next = 11L)
            net.endDeferringFouling(flushing = true)
            lines += "NET_A_DEF_MID|hasE10Foul=${net.foulingSpans.keys.any { it.edge == e10 }}"
            net.endDeferringFouling(flushing = true)
            lines += "NET_A_DEF_END|foulEq=${net.foulingSpans == net.workOutFouling()}|foul=${fmtFouling(net.foulingSpans)}"

            net.setSystems(mapOf(e9 to TrackSystem.SUSPENDED))
            net.setGauges(mapOf(e1 to TrackGauge.SHINKANSEN, e9 to TrackGauge.BROAD))
            val e9Lim2 = net.edge(e9)!!.speedLimits.joinToString(",") { "${it.start}-${it.end}@${it.speed}" }
            lines += "NET_A_SYSG|e9sys=${net.edge(e9)!!.system.rawValue}|e9g=${net.edge(e9)!!.gauge.code}|e1g=${net.edge(e1)!!.gauge.code}|e9lim=$e9Lim2"

            val json = encodeSorted(net)
            val decoded = RailwayNetworkEngine.RailwayNetwork.fromJson(json)
            lines += "NET_A_JSON|eq=${net == decoded}|jsonLen=${json.length}|jsonHash=${sha256(json)}"

            val savedE10 = net.edge(e10)!!
            net.removeEdge(e10, updatingFouling = false)
            net.moveNode(n14, WorldCoordinate(8000L, 150L, 0L))
            val g10New = TrackGeometry.of(net.node(n13)!!.position, net.node(n14)!!.position, TrackClearanceCurve.Straight, TrackProfile.UNIFORM)!!
            net.restoreEdge(savedE10, TrackClearanceCurve.Straight, emptyList(), g10New)
            net.refreshFouling(setOf(e10))
            lines += "NET_A_RESTORE|e10len=${net.edge(e10)!!.length}|foulEq=${net.foulingSpans == net.workOutFouling()}|foul=${fmtFouling(net.foulingSpans)}"
            net.removeEdge(e10, updatingFouling = true)
            net.removeNode(n13)
            net.removeNode(n14)
            lines += "NET_A_REM|nodes=${net.nodes.size}|edges=${net.edges.size}|foulEq=${net.foulingSpans == net.workOutFouling()}"

            net.beginDeferringFouling()
            net.removeEdge(e6)
            net.endDeferringFouling(flushing = false)
            lines += "NET_A_NOFLUSH|edges=${net.edges.size}|foulCount=${net.foulingSpans.size}"
        }

        // 1d. 42 bad/edge RailwayNetwork JSON cases
        val baseNodes = """[{"id":1,"x":0,"y":0,"z":0},{"id":2,"x":2048,"y":0,"z":0},{"id":3,"x":4096,"y":0,"z":0}]"""
        val baseEdge1 = """{"curve":{"straight":{}},"from":1,"id":1,"to":2}"""
        val baseEdge2 = """{"curve":{"straight":{}},"from":2,"id":2,"to":3}"""
        val netJsonCases = listOf(
            "empty_pristine" to """{"edges":[],"nextEdgeID":1,"nextNodeID":1,"nodes":[]}""",
            "empty_zero_next" to """{"edges":[],"nextEdgeID":0,"nextNodeID":0,"nodes":[]}""",
            "empty_neg_next" to """{"edges":[],"nextEdgeID":-5,"nextNodeID":-3,"nodes":[]}""",
            "node_id_zero" to """{"edges":[],"nextEdgeID":1,"nextNodeID":5,"nodes":[{"id":0,"x":0,"y":0,"z":0}]}""",
            "node_id_ge_next" to """{"edges":[],"nextEdgeID":1,"nextNodeID":2,"nodes":[{"id":2,"x":0,"y":0,"z":0}]}""",
            "node_unsorted" to """{"edges":[],"nextEdgeID":1,"nextNodeID":5,"nodes":[{"id":2,"x":0,"y":0,"z":0},{"id":1,"x":100,"y":0,"z":0}]}""",
            "node_dup_id" to """{"edges":[],"nextEdgeID":1,"nextNodeID":5,"nodes":[{"id":1,"x":0,"y":0,"z":0},{"id":1,"x":100,"y":0,"z":0}]}""",
            "node_dup_pos" to """{"edges":[],"nextEdgeID":1,"nextNodeID":5,"nodes":[{"id":1,"x":0,"y":0,"z":0},{"id":2,"x":0,"y":0,"z":0}]}""",
            "node_beyond_limit" to """{"edges":[],"nextEdgeID":1,"nextNodeID":5,"nodes":[{"id":1,"x":536870913,"y":0,"z":0}]}""",
            "edge_id_zero" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":0,"to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_id_ge_next" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":5,"to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_unsorted" to """{"edges":[{"curve":{"straight":{}},"from":2,"id":2,"to":3},{"curve":{"straight":{}},"from":1,"id":1,"to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_same_node" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"to":1}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_missing_node" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"to":9}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_explicit_conv_sys" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"system":"conventional","to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_mountain_guideway" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"mountain":true,"system":"maglev","to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_explicit_mountain_false" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"mountain":false,"to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_explicit_default_gauge" to """{"edges":[{"curve":{"straight":{}},"from":1,"gauge":{"rails":[1067]},"id":1,"to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_guideway_with_gauge" to """{"edges":[{"curve":{"straight":{}},"from":1,"gauge":{"rails":[1435]},"id":1,"system":"straddle","to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_mixed_systems_at_node" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"system":"maglev","to":2},$baseEdge2],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_auto_empty_sections" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"sections":[],"structure":"automatic","to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_surface_empty_sections" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"sections":[],"structure":"surface","to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_surface_nonempty_sections" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"sections":[{"kind":"surface","lengths":2}],"structure":"surface","to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_auto_adj_same_kind" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"sections":[{"kind":"surface","lengths":1},{"kind":"surface","lengths":1}],"structure":"automatic","to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_auto_sum_mismatch" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"sections":[{"kind":"surface","lengths":1}],"structure":"automatic","to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_auto_zero_lengths" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"sections":[{"kind":"surface","lengths":0},{"kind":"tunnel","lengths":2}],"structure":"automatic","to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_auto_valid" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"sections":[{"kind":"surface","lengths":1},{"kind":"tunnel","lengths":1}],"structure":"automatic","to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_null_profile" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"profile":null,"to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_null_structure" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"structure":null,"to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_null_mountain" to """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"mountain":null,"to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "edge_null_gauge" to """{"edges":[{"curve":{"straight":{}},"from":1,"gauge":null,"id":1,"to":2}],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "plat_overlap" to """{"edges":[$baseEdge1],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes,"platforms":[{"edge":1,"end":600,"start":100,"station":1},{"edge":1,"end":800,"start":500,"station":2}]}""",
            "plat_unsorted" to """{"edges":[$baseEdge1],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes,"platforms":[{"edge":1,"end":800,"start":500,"station":2},{"edge":1,"end":400,"start":100,"station":1}]}""",
            "plat_missing_edge" to """{"edges":[$baseEdge1],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes,"platforms":[{"edge":9,"end":400,"start":100,"station":1}]}""",
            "plat_touching_valid" to """{"edges":[$baseEdge1],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes,"platforms":[{"edge":1,"end":500,"start":100,"station":1},{"edge":1,"end":900,"start":500,"station":2}]}""",
            "exempt_bad_order" to """{"edges":[$baseEdge1,$baseEdge2],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes,"spacingExemptions":[[2,1]]}""",
            "exempt_dup" to """{"edges":[$baseEdge1,$baseEdge2],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes,"spacingExemptions":[[1,2],[1,2]]}""",
            "exempt_unknown" to """{"edges":[$baseEdge1],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes,"spacingExemptions":[[1,9]]}""",
            "closed_unsorted" to """{"closedEdges":[2,1],"edges":[$baseEdge1,$baseEdge2],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "closed_unknown" to """{"closedEdges":[9],"edges":[$baseEdge1],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "closing_and_closed" to """{"closedEdges":[1],"closingEdges":[1],"edges":[$baseEdge1],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
            "closing_valid" to """{"closedEdges":[1],"closingEdges":[2],"edges":[$baseEdge1,$baseEdge2],"nextEdgeID":5,"nextNodeID":5,"nodes":$baseNodes}""",
        )
        for ((name, raw) in netJsonCases) {
            lines += "NET_JSON|$name|${decodeNetworkOk(raw)}"
        }

        // 1e. Real SaveFixtures RailwayNetwork round-trips
        val fixtures = listOf(
            "v56-block-sections.json",
            "v107-terminal-platform-wait.json",
            "v109-station-sounds.json",
            "v114-track-gauge.json",
            "v122-signal-station.json",
        )
        for (fname in fixtures) {
            val rootObj = MultiRegionJsonObject(fixture(fname))
            val worldObj = MultiRegionJsonObject(rootObj.value("world"))
            val net = RailwayNetworkEngine.RailwayNetwork.fromJson(worldObj.value("network"))
            val reEnc = encodeSorted(net)
            val reDec = RailwayNetworkEngine.RailwayNetwork.fromJson(reEnc)
            val portals = net.nodes.filter { net.isTunnelPortal(it.id) }.map { it.id.networkNumber ?: 0L }
            lines += "NET_FIX|$fname|n=${net.nodes.size}|e=${net.edges.size}|p=${net.platforms.size}|f=${net.foulingSpans.size}|portals=$portals|eq=${net == reDec}|hash=${sha256(reEnc)}"
        }

        val joined = lines.joinToString("\n", postfix = "\n")
        assertEquals(595, lines.size)
        assertEquals("345d2afb41af479f64315e8d1aabcb0245eaaefafb0b34c8cea5ba98463cf962", sha256(joined))
    }

    @Test
    fun swiftGoldenSweep2RouteResources() {
        val lines = mutableListOf<String>()
        val rng = SplitMix64(2193_02uL)
        val net = buildRoutingNetwork()

        // 2a. EdgeTable
        val table = RouteResourcesEngine.EdgeTable<Int>()
        table.append(TrackEdgeID.edge(2), 20)
        table.append(TrackEdgeID.edge(5), 50)
        table.append(TrackEdgeID.edge(9), 90)
        val tRes = listOf(1, 2, 3, 5, 6, 9, 10).joinToString(",") { table[TrackEdgeID.edge(it)]?.toString() ?: "nil" }
        val table2 = RouteResourcesEngine.EdgeTable(
            mapOf(TrackEdgeID.edge(9) to 90, TrackEdgeID.edge(2) to 20, TrackEdgeID.edge(5) to 50),
        )
        lines += "ET|$tRes|edges=${table2.edges.map { it.networkNumber ?: 0L }}|vals=${table2.allValues}"

        // 2b. stretchFacts, isFoulingEnd, foulingEndsTable
        val pMemo = RouteNeedsEngine.PathMemo()
        val fTable = RouteNeedsEngine.foulingEndsTable(net, pMemo)
        lines += "FTABLE|${fTable.joinToString(",") { (it.toInt() and 0xFF).toString() }}"
        for (edge in net.edges) {
            val sf = RouteResourcesEngine.stretchFacts(net, edge.id)!!
            val ff = RouteResourcesEngine.isFoulingEnd(net, edge.id, edge.from)
            val ft = RouteResourcesEngine.isFoulingEnd(net, edge.id, edge.to)
            lines += "SF|${edge.id.networkNumber ?: 0L}|${sf.from.networkNumber ?: 0L}->${sf.to.networkNumber ?: 0L}|L=${sf.length}|sp=${sf.spans.size}|ff=$ff|ft=$ft"
        }
        lines += "SF_NIL|${RouteResourcesEngine.stretchFacts(net, TrackEdgeID.edge(999)) == null}|feNil=${RouteResourcesEngine.isFoulingEnd(net, TrackEdgeID.edge(999), TrackNodeID.node(1))}"

        // 2c. 250 seeded stretch lists
        val edgeCount = net.edges.size
        for (i in 0 until 250) {
            val cnt = 1 + rng.nextInt(4)
            val stretches = mutableListOf<RouteResourcesEngine.TrackStretch>()
            repeat(cnt) {
                if (rng.nextInt(25) == 0) {
                    stretches += RouteResourcesEngine.TrackStretch(TrackTraversal(TrackEdgeID.edge(99), TrackEdgeDirection.FORWARD), 0L, 100L)
                    return@repeat
                }
                val edge = net.edges[rng.nextInt(edgeCount)]
                val dir = if (rng.nextBool()) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
                val a: Long
                val b: Long
                when (rng.nextInt(5)) {
                    0 -> {
                        a = 0L
                        b = edge.length
                    }

                    1 -> {
                        val pt = rng.nextLong(edge.length + 1L)
                        a = pt
                        b = pt
                    }

                    2 -> {
                        a = 0L
                        b = minOf(edge.length, 1023L + rng.nextLong(3L))
                    }

                    3 -> {
                        val rem = minOf(edge.length, 1023L + rng.nextLong(3L))
                        a = edge.length - rem
                        b = edge.length
                    }

                    else -> {
                        val p1 = rng.nextLong(edge.length + 1L)
                        val p2 = rng.nextLong(edge.length + 1L)
                        a = minOf(p1, p2)
                        b = maxOf(p1, p2)
                    }
                }
                stretches += RouteResourcesEngine.TrackStretch(TrackTraversal(edge.id, dir), a, b)
            }
            val res = RouteResourcesEngine.resources(net, stretches)
            val fNodes = RouteResourcesEngine.foulingNodes(net, stretches)
            val cov1 = RouteResourcesEngine.cover(net, stretches)
            val cov2 = RouteResourcesEngine.cover(net, stretches, fTable)
            val matches = cov1.matches(cov2)
            val unionRes = (res + fNodes).toSet().sorted()
            val covRes = cov1.resources.toSet().sorted()
            val eqSet = (unionRes == covRes)
            val bStr = cov1.edges.map { e ->
                val bd = cov1.bounds(e)!!
                val anyHit = cov1.anySpan(e, from = maxOf(0L, bd.low - 100L), to = bd.high + 100L) { it.start >= bd.low }
                "${e.networkNumber ?: 0L}:${bd.low}-${bd.high}:$anyHit"
            }
            val sampleRes = unionRes.filterIndexed { idx, _ -> idx % 2 == 0 }
            val keptAll = cov1.kept(unionRes)
            val keptHalf = cov1.kept(sampleRes)
            val keptRev = cov1.kept(unionRes.reversed())
            val containsAll = unionRes.all { it in cov1 }
            lines += "RR|$i|m=$matches|eq=$eqSet|cA=$containsAll|kAll=${keptAll.size}|kH=${keptHalf.size}|kR=${keptRev.size}|n=${covRes.size}|b=${bStr.joinToString(",")}|r=${fmtResSorted(covRes)}"
        }

        // 2d. isWithinJunctionZone, firstTrainHolding, fouls, isSpanOf
        for (edge in net.edges.take(6)) {
            for (span in net.spans(edge.id, edge.length)) {
                val r = TrackResource.Span(span)
                val wf = RouteResourcesEngine.isWithinJunctionZone(net, r, edge.from)
                val wt = RouteResourcesEngine.isWithinJunctionZone(net, r, edge.to)
                val wo = RouteResourcesEngine.isWithinJunctionZone(net, r, TrackNodeID.node(12))
                lines += "JZ|${fmtSpan(span)}|f=$wf|t=$wt|o=$wo|isE1=${RouteResourcesEngine.isSpanOf(r, TrackEdgeID.edge(1))}"
            }
        }
        val t1 = Train(id = TrainID.of(1), name = "T1", position = null, reservation = listOf(TrackResource.Node(TrackNodeID.node(3))))
        val t2 = Train(
            id = TrainID.of(2),
            name = "T2",
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(2), TrackEdgeDirection.FORWARD), 2500L),
            cars = 4,
            trailEdges = listOf(TrackEdgeID.edge(1)),
        )
        val t3 = Train(
            id = TrainID.of(3),
            name = "T3",
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(12), TrackEdgeDirection.FORWARD), 50_000L),
        )
        val trains = listOf(t1, t2, t3)
        for (nodeNum in listOf(1, 2, 3, 4, 5, 11, 12)) {
            val hit = RouteResourcesEngine.firstTrainHolding(net, trains, listOf(TrackNodeID.node(nodeNum))) {
                RouteNeedsEngine.held(net, it)
            }
            lines += "FTH|$nodeNum|${hit?.rawValue?.toString() ?: "nil"}"
        }
        val multiHit = RouteResourcesEngine.firstTrainHolding(net, trains, listOf(TrackNodeID.node(4), TrackNodeID.node(2))) {
            RouteNeedsEngine.held(net, it)
        }
        lines += "FTH_MULTI|${multiHit?.rawValue?.toString() ?: "nil"}"
        val sE2 = net.spans(TrackEdgeID.edge(2), 3000L).map { TrackResource.Span(it) }.toSet()
        val sE5 = net.spans(TrackEdgeID.edge(5), net.edge(TrackEdgeID.edge(5))!!.length).map { TrackResource.Span(it) }.toSet()
        val sE12 = net.spans(TrackEdgeID.edge(12), 200_000L).map { TrackResource.Span(it) }.toSet()
        lines += "FOULS|e2_e5=${RouteResourcesEngine.fouls(net, sE2) { it in sE5 }}|e2_e12=${RouteResourcesEngine.fouls(net, sE2) { it in sE12 }}"

        val joined = lines.joinToString("\n", postfix = "\n")
        assertEquals(294, lines.size)
        assertEquals("f6b058948a1b59b7b5b50bd5742578c70781288c6d033c3c0a46ee3b2ffc694d", sha256(joined))
    }

    @Test
    fun swiftGoldenSweep3RouteFollowing() {
        val lines = mutableListOf<String>()
        val rng = SplitMix64(2193_03uL)
        val net = buildRoutingNetwork()

        // 3a. authorityEnvelopes, authorityEnd, authorityEnvelope, reservationExtending, isAuthority, longestAuthority
        run {
            val world = makeWorld(net, trafficControl = true, blockSections = false)
            val t = Train(
                id = TrainID.of(1),
                name = "F1",
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD), 1000L),
                cars = 3,
                trailEdges = listOf(TrackEdgeID.edge(8)),
                movement = TrainCoreMovement(
                    rate = 100L,
                    cursor = 0,
                    edges = listOf(TrackEdgeID.edge(2), TrackEdgeID.edge(3), TrackEdgeID.edge(4), TrackEdgeID.edge(11)),
                    end = 50_000L,
                ),
            )
            val envs = RouteFollowingEngine.authorityEnvelopes(world, t)
            lines += "ENV_LEN|${envs.length}|stretches=${envs.stretches.joinToString(",") { fmtStretch(it) }}|ends=${envs.ends}|base=${fmtResSorted(envs.base)}"

            val probeDists = longArrayOf(-100L, 0L, 1L, 500L, 1999L, 2000L, 2001L, 5000L, 8000L, 11000L, 25000L, 60999L, 61000L, 61001L, 100_000L)
            for (d in probeDists) {
                val ae = RouteFollowingEngine.authorityEnd(envs, d)
                val envSet = RouteFollowingEngine.authorityEnvelope(net, envs, d)
                lines += "AEND|$d|i=${ae.index}|p=${fmtStretch(ae.part)}|n=${envSet.size}|h=${sha256(fmtResSorted(envSet))}"
            }

            val satEnv = RouteFollowingEngine.AuthorityEnvelopes(
                stretches = listOf(
                    RouteResourcesEngine.TrackStretch(TrackTraversal(TrackEdgeID.edge(11), TrackEdgeDirection.FORWARD), 0L, Long.MAX_VALUE - 10L),
                    RouteResourcesEngine.TrackStretch(TrackTraversal(TrackEdgeID.edge(12), TrackEdgeDirection.FORWARD), 0L, 100L),
                ),
                ends = listOf(Long.MAX_VALUE - 10L, Long.MAX_VALUE),
                base = emptyList(),
            )
            for (d in longArrayOf(-1L, 0L, Long.MAX_VALUE - 10L, Long.MAX_VALUE - 5L, Long.MAX_VALUE)) {
                val ae = RouteFollowingEngine.authorityEnd(satEnv, d)
                lines += "SAT_AEND|$d|i=${ae.index}|p=${fmtStretch(ae.part)}"
            }

            val resAt5k = RouteFollowingEngine.authorityEnvelope(net, envs, 5000L).sorted()
            val extPairs = listOf(0L to 1000L, 5000L to 5000L, 5000L to 9000L, 5000L to 61000L, -5L to 3000L, 8000L to 5000L)
            for ((held, to) in extPairs) {
                val fast = RouteFollowingEngine.reservationExtending(net, resAt5k, envs, held, to)
                val naive = (resAt5k.toSet() + RouteFollowingEngine.authorityEnvelope(net, envs, to)).sorted()
                val unordered = RouteFollowingEngine.reservationExtending(net, resAt5k.reversed(), envs, held, to)
                lines += "REXT|$held->$to|eqN=${fast == naive}|eqU=${unordered == naive}|n=${fast.size}|h=${sha256(fmtResList(fast))}"
            }

            for (i in 0 until 60) {
                val barrier = rng.nextLong(envs.length + 5000L)
                val low = rng.nextLong(maxOf(1L, minOf(barrier, envs.length) + 1L))
                val limit: Long? = if (rng.nextBool()) rng.nextLong(envs.length + 2000L) else null
                val clearBase = (i % 10 != 0)
                val clearStretch: (RouteResourcesEngine.TrackStretch) -> Boolean = { s ->
                    val idx = envs.stretches.indexOfFirst { it.traversal == s.traversal }.let { if (it >= 0) it else 0 }
                    val stStart = if (idx == 0) 0L else envs.ends[idx - 1]
                    stStart + (s.to - s.from) <= barrier
                }
                val la1 = RouteFollowingEngine.longestAuthority(envs, low, clearBase, clearStretch)
                val la2 = RouteFollowingEngine.longestAuthority(envs, low, limit, clearBase, 0, clearStretch)
                val isa = RouteFollowingEngine.isAuthority(envs, barrier, clearBase, clearStretch)
                lines += "LA|$i|b=$barrier|low=$low|lim=${limit?.toString() ?: "nil"}|cb=$clearBase|la1=$la1|la2=$la2|isa=$isa"
            }
        }

        // 3b. authority(of:), isFollowing, reserves, claim, ways, arrived, stopping, stopsOn, isOnlyWay, isLeading
        run {
            val tt = listOf(
                ScheduledStop(StationID(2L), GameTime(0L), GameTime(60L)),
                ScheduledStop(StationID(4L), GameTime(3000L), GameTime(3060L)),
            )
            val t1 = Train(
                id = TrainID.of(1),
                name = "Lead",
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(11), TrackEdgeDirection.FORWARD), 150_000L),
                movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(TrackEdgeID.edge(12)), end = 199_000L),
                timetable = tt,
                timetablePeriod = 7_200L,
                execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            )
            val t2 = Train(
                id = TrainID.of(2),
                name = "Follow",
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD), 2000L),
                movement = TrainCoreMovement(
                    rate = 100L,
                    cursor = 0,
                    edges = listOf(TrackEdgeID.edge(2), TrackEdgeID.edge(3), TrackEdgeID.edge(4), TrackEdgeID.edge(11), TrackEdgeID.edge(12)),
                    end = 199_000L,
                ),
                timetable = tt,
                timetablePeriod = 7_200L,
                execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            )

            for (bs in listOf(false, true)) {
                val trains = mutableListOf(t1, t2)
                var world = makeWorld(net, trains.toList(), trafficControl = true, blockSections = bs)
                val r1 = RouteNeedsEngine.reserving(world, t1)
                if (r1 is RouteNeedsEngine.Reserving.Granted) {
                    trains[0] = r1.train
                    world = world.copy(trains = trains.toList())
                }
                val memo = RouteNeedsEngine.DirectionMemo()
                val t2Cover = RouteNeedsEngine.envelopeCover(world, world.trains[1], memo)
                val fol = RouteFollowingEngine.followingAuthority(world, world.trains[1], t2Cover, memo = memo)
                val leadCheck = RouteFollowingEngine.isLeading(world, world.trains[0], t2Cover, world.trains[1], memo.paths)
                if (fol != null) {
                    trains[1] = fol
                    world = world.copy(trains = trains.toList())
                }
                val auth = RouteFollowingEngine.authority(world, world.trains[1], memo)
                val authNoMemo = RouteFollowingEngine.authority(world, world.trains[1])
                val cl = RouteFollowingEngine.claim(world, world.trains[1])
                val stop1 = RouteFollowingEngine.stopping(world, world.trains[0])
                val stopsOnT2 = RouteFollowingEngine.stopsOn(world, t2Cover, world.trains[0])
                val arr1 = RouteFollowingEngine.arrived(world, world.trains[0])
                val arrStr = arr1.position?.let { "${fmtTrav(it.traversal)}@${it.offset}" } ?: "nil"
                val ways1 = RouteFollowingEngine.ways(world, world.trains[0]).map { fmtTrav(it) }.sorted().joinToString(",")
                lines += "FOL|bs=$bs|lead=$leadCheck|granted=${fol != null}|aL=${auth?.left?.toString() ?: "nil"}|aEq=${auth?.left == authNoMemo?.left}|resN=${world.trains[1].reservation.size}|cl=${cl?.let { "${it.route.size}/${it.waiting.size}" } ?: "nil"}|stopsOn=$stopsOnT2|stopOcc=${stop1.occupied.size}|arrPos=$arrStr|ways=$ways1"
                val t1Term = world.trains[0].copy(timetablePeriod = null)
                val leadTerm = RouteFollowingEngine.isLeading(world, t1Term, t2Cover, world.trains[1], memo.paths)
                val t1Rev = world.trains[0].copy(
                    timetable = listOf(tt[0], ScheduledStop(StationID(4L), GameTime(3000L), GameTime(3060L), reverses = true)),
                )
                val leadRev = RouteFollowingEngine.isLeading(world, t1Rev, t2Cover, world.trains[1], memo.paths)
                lines += "FOL_NEG|bs=$bs|leadTerm=$leadTerm|leadRev=$leadRev"
            }

            lines += "ONLYWAY|single=${RouteFollowingEngine.isOnlyWay(net, StationID(1L), setOf(TrackEdgeID.edge(1)), TrackNodeID.node(2))}|noLead=${RouteFollowingEngine.isOnlyWay(net, StationID(1L), emptySet(), TrackNodeID.node(2))}|farSt4=${RouteFollowingEngine.isOnlyWay(net, StationID(4L), setOf(TrackEdgeID.edge(11)), TrackNodeID.node(5))}"
        }

        // 3c. Advancing behind standing train
        run {
            val tt = listOf(
                ScheduledStop(StationID(2L), GameTime(0L), GameTime(60L)),
                ScheduledStop(StationID(4L), GameTime(2000L), GameTime(2060L)),
                ScheduledStop(StationID(1L), GameTime(5000L), GameTime(5060L)),
            )
            val standing = Train(
                id = TrainID.of(1),
                name = "Stand",
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(12), TrackEdgeDirection.FORWARD), 199_000L),
                movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = emptyList(), end = 199_000L),
                timetable = tt,
                execution = ServiceDwellExecution.WaitingAtStop(1, 0L),
            )
            val follower = Train(
                id = TrainID.of(2),
                name = "Behind",
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD), 2000L),
                movement = TrainCoreMovement(
                    rate = 100L,
                    cursor = 0,
                    edges = listOf(TrackEdgeID.edge(2), TrackEdgeID.edge(3), TrackEdgeID.edge(4), TrackEdgeID.edge(11), TrackEdgeID.edge(12)),
                    end = 199_000L,
                ),
                timetable = tt,
                execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            )
            val world = makeWorld(net, listOf(standing, follower), trafficControl = true, blockSections = true)
            val memo = RouteNeedsEngine.DirectionMemo()
            val fCover = RouteNeedsEngine.envelopeCover(world, follower, memo)
            val fNoAdv = RouteFollowingEngine.followingAuthority(world, follower, fCover, advancingBehindStanding = false, memo = memo)
            val fAdv = RouteFollowingEngine.followingAuthority(world, follower, fCover, advancingBehindStanding = true, memo = memo)
            lines += "ADV_STAND|noAdv=${fNoAdv != null}|adv=${fAdv != null}"
        }

        // 3d. reserves checks
        run {
            val pMemo = RouteNeedsEngine.PathMemo()
            val fTable = RouteNeedsEngine.foulingEndsTable(net, pMemo)
            val stretches = listOf(
                RouteResourcesEngine.TrackStretch(TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD), 1000L, 3000L),
                RouteResourcesEngine.TrackStretch(TrackTraversal(TrackEdgeID.edge(2), TrackEdgeDirection.FORWARD), 0L, 2000L),
                RouteResourcesEngine.TrackStretch(TrackTraversal(TrackEdgeID.edge(5), TrackEdgeDirection.BACKWARD), 500L, 2500L),
            )
            val full = (RouteResourcesEngine.resources(net, stretches) + RouteResourcesEngine.foulingNodes(net, stretches)).toSet().sorted()
            val rtOrd = RouteNeedsEngine.ReservedTrack(full)
            val rtUnord = RouteNeedsEngine.ReservedTrack(full.reversed())
            val rtMissing = RouteNeedsEngine.ReservedTrack(full.drop(1))
            for ((idx, s) in stretches.withIndex()) {
                lines += "RESV|$idx|o1=${RouteFollowingEngine.reserves(net, rtOrd, s)}|o2=${RouteFollowingEngine.reserves(net, rtOrd, s, fTable)}|u=${RouteFollowingEngine.reserves(net, rtUnord, s)}|m=${RouteFollowingEngine.reserves(net, rtMissing, s)}"
            }
        }

        val joined = lines.joinToString("\n", postfix = "\n")
        assertEquals(96, lines.size)
        assertEquals("841069dc6d54839e901db1d3bc173376b12e8820bcafff37658268ee2fb83125", sha256(joined))
    }

    @Test
    fun swiftGoldenSweep4RouteNeeds() {
        val lines = mutableListOf<String>()
        val rng = SplitMix64(2193_04uL)
        val net = buildRoutingNetwork()

        // 4a. Places
        run {
            val p = RouteNeedsEngine.Places()
            for (x in listOf(5, 2, 8, 2, 0, 5, 1, 9, 0)) {
                p.insert(x)
                lines += "PL_INS|$x|${p.toIntList()}|empty=${p.isEmpty}"
            }
            for (x in listOf(2, 0, 99, 9, 5, 1, 8)) {
                p.remove(x)
                lines += "PL_REM|$x|${p.toIntList()}|empty=${p.isEmpty}"
            }
        }

        // 4b. ReservedTrack
        run {
            val e1Spans = net.spans(TrackEdgeID.edge(1), 3000L)
            val e2Spans = net.spans(TrackEdgeID.edge(2), 3000L)
            val orderedRes = (
                listOf(TrackResource.Node(TrackNodeID.node(1)), TrackResource.Node(TrackNodeID.node(2))) +
                    e1Spans.map(TrackResource::Span) +
                    e2Spans.map(TrackResource::Span)
                ).sorted()
            val rt = RouteNeedsEngine.ReservedTrack(orderedRes)
            val rtBad = RouteNeedsEngine.ReservedTrack(orderedRes.reversed())
            lines += "RT_META|ord=${rt.isOrdered}|nc=${rt.nodeCount}|long=${rt.longest}|edges=${rt.runs.edges.map { it.networkNumber ?: 0L }}|badOrd=${rtBad.isOrdered}|badNc=${rtBad.nodeCount}|badLong=${rtBad.longest}"
            val queries = listOf(Triple(1, 0L, 3000L), Triple(1, 500L, 1500L), Triple(1, 1200L, 800L), Triple(2, 1000L, 2000L), Triple(3, 0L, 1000L))
            for ((e, lo, hi) in queries) {
                val sl = rt.spans(TrackEdgeID.edge(e), lo, hi)!!.joinToString(",") { fmtRes(it) }
                lines += "RT_SP|$e:$lo-$hi|$sl"
            }
            lines += "RT_CA|full=${rt.containsAll(e1Spans, 0L, 3000L, 3000L)}|mid=${rt.containsAll(e1Spans, 600L, 2100L, 3000L)}|bad=${rtBad.containsAll(e1Spans, 0L, 3000L, 3000L)}"
        }

        // 4c. bodyStretches, bodyMayTouch, routeStretches, routeEnvelope
        run {
            val t0 = Train(id = TrainID.of(1), name = "Unplaced")
            val rs0 = RouteNeedsEngine.routeStretches(net, t0)
            val re0 = RouteNeedsEngine.routeEnvelope(net, t0)
            lines += "BS_UNPL|bs=${RouteNeedsEngine.bodyStretches(net, t0).size}|rs=${rs0.stretches.size}/${rs0.moves}|re=${re0.resources.size}/${re0.moves}|touch=${RouteNeedsEngine.bodyMayTouch(setOf(TrackEdgeID.edge(1)), t0)}"

            val tA = Train(
                id = TrainID.of(2),
                name = "A",
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(2), TrackEdgeDirection.FORWARD), 500L),
                cars = 4,
                trailEdges = listOf(TrackEdgeID.edge(1), TrackEdgeID.edge(8)),
                movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(TrackEdgeID.edge(3), TrackEdgeID.edge(999)), end = 500L),
            )
            val bsA = RouteNeedsEngine.bodyStretches(net, tA)
            val rsA = RouteNeedsEngine.routeStretches(net, tA)
            val reA = RouteNeedsEngine.routeEnvelope(net, tA)
            lines += "BS_A|bs=${bsA.joinToString(",") { fmtStretch(it) }}|rs=${rsA.stretches.joinToString(",") { fmtStretch(it) }}|m=${rsA.moves}|reN=${reA.resources.size}|t1=${RouteNeedsEngine.bodyMayTouch(setOf(TrackEdgeID.edge(8)), tA)}|t2=${RouteNeedsEngine.bodyMayTouch(setOf(TrackEdgeID.edge(4)), tA)}"

            val tB = Train(
                id = TrainID.of(3),
                name = "B",
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD), 1500L),
                movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = emptyList(), end = 1000L),
            )
            val rsB = RouteNeedsEngine.routeStretches(net, tB)
            lines += "RS_PAST|rs=${rsB.stretches.joinToString(",") { fmtStretch(it) }}|m=${rsB.moves}"
        }

        // 4d. TrackHolders, BlockedTrack, holder, incremental updates, settleClaims, reserving, followerCutOff
        run {
            val tt = listOf(
                ScheduledStop(StationID(2L), GameTime(0L), GameTime(60L)),
                ScheduledStop(StationID(4L), GameTime(3000L), GameTime(3060L)),
            )
            val t1 = Train(
                id = TrainID.of(1),
                name = "T1",
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(11), TrackEdgeDirection.FORWARD), 150_000L),
                movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(TrackEdgeID.edge(12)), end = 199_000L),
                timetable = tt,
                timetablePeriod = 7_200L,
                execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            )
            val t2 = Train(
                id = TrainID.of(2),
                name = "T2",
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD), 1500L),
                movement = TrainCoreMovement(
                    rate = 100L,
                    cursor = 0,
                    edges = listOf(TrackEdgeID.edge(2), TrackEdgeID.edge(3), TrackEdgeID.edge(4), TrackEdgeID.edge(11), TrackEdgeID.edge(12)),
                    end = 199_000L,
                ),
                timetable = tt,
                timetablePeriod = 7_200L,
                execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            )
            val t3 = Train(
                id = TrainID.of(3),
                name = "T3",
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(6), TrackEdgeDirection.FORWARD), 1000L),
                movement = TrainCoreMovement(
                    rate = 100L,
                    cursor = 0,
                    edges = listOf(TrackEdgeID.edge(7), TrackEdgeID.edge(11), TrackEdgeID.edge(12)),
                    end = 199_000L,
                ),
                timetable = tt,
                execution = ServiceDwellExecution.TravellingToStop(1, 0L),
                reservation = net.spans(TrackEdgeID.edge(6), 3000L).map(TrackResource::Span).reversed(),
            )
            val t4 = Train(id = TrainID.of(4), name = "T4")
            val t5 = Train(
                id = TrainID.of(5),
                name = "T5",
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(8), TrackEdgeDirection.FORWARD), 2500L),
                movement = TrainCoreMovement(
                    rate = 100L,
                    cursor = 0,
                    edges = listOf(TrackEdgeID.edge(1), TrackEdgeID.edge(2), TrackEdgeID.edge(3), TrackEdgeID.edge(4), TrackEdgeID.edge(11), TrackEdgeID.edge(12)),
                    end = 199_000L,
                ),
                timetable = tt,
                timetablePeriod = 7_200L,
                execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            )

            for (bs in listOf(false, true)) {
                val initList = mutableListOf(t1, t2, t4, t5)
                var world = makeWorld(net, initList.toList(), trafficControl = true, blockSections = bs, now = 100L)
                val memo = RouteNeedsEngine.DirectionMemo()
                val r1 = RouteNeedsEngine.reserving(world, world.trains[0], following = true, memo = memo)
                if (r1 is RouteNeedsEngine.Reserving.Granted) {
                    initList[0] = r1.train
                    world = world.copy(trains = initList.toList())
                }
                val r2 = RouteNeedsEngine.reserving(world, world.trains[1], following = true, memo = memo)
                if (r2 is RouteNeedsEngine.Reserving.Granted) {
                    initList[1] = r2.train
                    world = world.copy(trains = initList.toList())
                }
                val fullList = mutableListOf(world.trains[0], world.trains[1], t3, world.trains[2], world.trains[3])
                world = world.copy(trains = fullList.toList())
                val r5 = RouteNeedsEngine.reserving(world, world.trains[4], following = true, memo = memo)
                if (r5 is RouteNeedsEngine.Reserving.Granted) {
                    fullList[4] = r5.train
                    world = world.copy(trains = fullList.toList())
                }

                val hAudit = RouteNeedsEngine.HolderAudit()
                world = world.copy(holderAudit = hAudit)
                val holders1 = RouteNeedsEngine.trackHolders(world, memo)
                val rebuilt1 = RouteNeedsEngine.trackHolders(world)
                val relStr = holders1.released.keys.sorted().joinToString(";") { k ->
                    "${k.rawValue}:${holders1.released.getValue(k).sorted().map { it.rawValue }}"
                }
                lines += "TH_INIT|bs=$bs|match=${holders1.matches(rebuilt1)}|claims=${holders1.claims.keys.sorted().map { it.rawValue }}|rel=$relStr"
                val c2 = holders1.claims[TrainID.of(2)]
                val c3 = holders1.claims[TrainID.of(3)]
                if (c2 != null && c3 != null) {
                    lines += "TH_BINDS|bs=$bs|c2b3=${holders1.binds(c2, TrainID.of(3))}|c3b2=${holders1.binds(c3, TrainID.of(2))}|c2b1=${holders1.binds(c2, TrainID.of(1))}|c3rest=${c3.rest.size}"
                }

                val fTable = RouteNeedsEngine.foulingEndsTable(net, memo.paths)
                var blockMismatches = 0
                var holderMismatches = 0
                var blockHits = 0
                repeat(120) {
                    val edge = net.edges[rng.nextInt(net.edges.size)]
                    val dir = if (rng.nextBool()) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
                    val p1 = rng.nextLong(edge.length + 1L)
                    val p2 = rng.nextLong(edge.length + 1L)
                    val st = RouteResourcesEngine.TrackStretch(TrackTraversal(edge.id, dir), minOf(p1, p2), maxOf(p1, p2))
                    val cov = RouteResourcesEngine.cover(net, listOf(st), fTable)
                    val targetId = world.trains[rng.nextInt(world.trains.size)].id
                    val blk = RouteNeedsEngine.blockedTrack(except = targetId, holders = holders1)
                    val b1 = blk.blocks(st, net, fTable)
                    val b2 = blk.blocks(cov, net)
                    if (b1 != b2) blockMismatches += 1
                    if (b1) blockHits += 1
                    val h1 = RouteNeedsEngine.holder(net, cov, except = targetId, holders = holders1)
                    val h2 = RouteNeedsEngine.holder(net, cov.resources.toSet(), except = targetId, holders = holders1)
                    if (h1 != h2) holderMismatches += 1
                }
                lines += "BLK_PARITY|bs=$bs|bm=$blockMismatches|hm=$holderMismatches|hits=$blockHits"

                val snap = world.trains
                val step2 = snap.toMutableList()
                step2[0] = step2[0].copy(position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(11), TrackEdgeDirection.FORWARD), 150_500L))
                world = world.copy(trains = step2.toList())
                val holders2 = RouteNeedsEngine.trackHolders(world, memo)
                val m2 = holders2.matches(RouteNeedsEngine.trackHolders(world))

                val step3 = step2.toMutableList()
                step3[2] = step3[2].copy(position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(6), TrackEdgeDirection.FORWARD), 1500L))
                step3[4] = step3[4].copy(position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(8), TrackEdgeDirection.FORWARD), 2600L))
                world = world.copy(trains = step3.toList())
                val holders3 = RouteNeedsEngine.trackHolders(world, memo)
                val m3 = holders3.matches(RouteNeedsEngine.trackHolders(world))

                world = world.copy(trains = snap)
                val holders4 = RouteNeedsEngine.trackHolders(world, memo)
                val m4 = holders4.matches(RouteNeedsEngine.trackHolders(world))
                lines += "TH_INC|bs=$bs|m2=$m2|m3=$m3|m4=$m4|upd=${hAudit.updates}|reb=${hAudit.rebuilds}|unc=${hAudit.unchanged}"

                world = world.copy(holderAudit = null)
                val cand = Train(
                    id = TrainID.of(6),
                    name = "C6",
                    position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(5), TrackEdgeDirection.FORWARD), 500L),
                    movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(TrackEdgeID.edge(6)), end = 2000L),
                )
                val ignStr = when (val ign = RouteNeedsEngine.reservingIgnoringClaims(world, cand, setOf(TrainID.of(2), TrainID.of(3)), memo)) {
                    null -> "nil"
                    is RouteNeedsEngine.Reserving.Granted -> "G:${ign.train.reservation.size}"
                    is RouteNeedsEngine.Reserving.Held -> "H:${ign.by.rawValue}"
                }
                lines += "IGN|bs=$bs|$ignStr"

                val aAudit = RouteNeedsEngine.AnswerAudit()
                world = world.copy(answerAudit = aAudit)
                val candCut = Train(
                    id = TrainID.of(7),
                    name = "Cut",
                    position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(7), TrackEdgeDirection.FORWARD), 1000L),
                    movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(TrackEdgeID.edge(11)), end = 150_000L),
                    timetable = listOf(
                        ScheduledStop(StationID(3L), GameTime(0L), GameTime(60L)),
                        ScheduledStop(StationID(4L), GameTime(2000L), GameTime(2060L), reverses = true),
                    ),
                    execution = ServiceDwellExecution.TravellingToStop(1, 0L),
                )
                val cut = RouteNeedsEngine.followerCutOff(world, candCut, memo = memo)
                val ks = RouteNeedsEngine.keptStanding(world, candCut, RouteFollowingEngine.occupied(net, candCut), memo)
                lines += "CUT|bs=$bs|cut=${cut?.rawValue?.toString() ?: "nil"}|ks=${ks.size}|chk=${aAudit.checked}"
            }
        }

        // 4e. destinationStation, arrivesLater
        run {
            val t = Train(
                id = TrainID.of(10),
                name = "D10",
                timetable = listOf(
                    ScheduledStop(StationID(2L), GameTime(0L), GameTime(60L)),
                    ScheduledStop(StationID(3L), GameTime(300L), GameTime(360L)),
                ),
                execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            )
            for (now in longArrayOf(179L, 180L, 181L)) {
                val w = makeWorld(net, listOf(t), trafficControl = true, blockSections = false, now = now)
                lines += "DST|now=$now|dest=${RouteNeedsEngine.destinationStation(t)?.rawValue?.toString() ?: "nil"}|later=${RouteNeedsEngine.arrivesLater(w, t)}"
            }
        }

        val joined = lines.joinToString("\n", postfix = "\n")
        assertEquals(40, lines.size)
        assertEquals("d4359c99ad1d67f0746b848e7e23449cbd11c30ec49c04d7a9e3c7808db80e0c", sha256(joined))
    }

    // endregion

    // region 3. Verified Swift Quirks & Edge-Case Parity

    @Test
    fun swiftQuirksPortedFaithfully() {
        // Quirk 1: Empty RailwayNetwork accepts nextNodeID <= 0 and nextEdgeID <= 0
        val emptyNeg = RailwayNetworkEngine.RailwayNetwork.fromJson("""{"edges":[],"nextEdgeID":-5,"nextNodeID":0,"nodes":[]}""")
        assertEquals(0L, emptyNeg.nextNodeNumber)
        assertEquals(-5L, emptyNeg.nextEdgeNumber)
        assertFalse(emptyNeg.isPristine)

        // Quirk 2: Explicit "mountain": false and non-automatic "sections": [] are accepted
        val explicitDefaults = RailwayNetworkEngine.RailwayNetwork.fromJson(
            """{"edges":[{"curve":{"straight":{}},"from":1,"id":1,"mountain":false,"sections":[],"to":2}],"nextEdgeID":2,"nextNodeID":3,"nodes":[{"id":1,"x":0,"y":0,"z":0},{"id":2,"x":2048,"y":0,"z":0}]}""",
        )
        assertEquals(1, explicitDefaults.edges.size)
        assertFalse(explicitDefaults.edges[0].mountain)
        assertTrue(explicitDefaults.edges[0].sections.isEmpty())

        // Quirk 3: removeNode removes node even while edges still end at it (dangling edge)
        val net3 = RailwayNetworkEngine.RailwayNetwork()
        val a3 = net3.addNode(WorldCoordinate(0L, 0L, 0L), next = 2L)
        val b3 = net3.addNode(WorldCoordinate(2048L, 0L, 0L), next = 3L)
        val g3 = TrackGeometry.of(net3.node(a3)!!.position, net3.node(b3)!!.position)!!
        val e3 = net3.addEdge(a3, b3, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, TrackProfileStructure.SURFACE, geometry = g3, next = 2L)
        net3.removeNode(a3)
        assertEquals(1, net3.nodes.size)
        assertEquals(1, net3.edges.size)
        assertNull(net3.node(net3.edge(e3)!!.from))
        assertNull(net3.geometry(e3))
        assertThrows(IllegalArgumentException::class.java) { net3.removeNode(TrackNodeID.node(99)) }

        // Quirk 4: arrived() does not update trailEdges when entering a new edge with offset < length
        val net4 = RailwayNetworkEngine.RailwayNetwork()
        val n1 = net4.addNode(WorldCoordinate(1000L, 1000L, 0L), next = 2L)
        val n2 = net4.addNode(WorldCoordinate(4000L, 1000L, 0L), next = 3L)
        val n3 = net4.addNode(WorldCoordinate(7000L, 1000L, 0L), next = 4L)
        val g1 = TrackGeometry.of(net4.node(n1)!!.position, net4.node(n2)!!.position)!!
        val g2 = TrackGeometry.of(net4.node(n2)!!.position, net4.node(n3)!!.position)!!
        val e1 = net4.addEdge(n1, n2, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, TrackProfileStructure.SURFACE, geometry = g1, next = 2L)
        val e2 = net4.addEdge(n2, n3, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, TrackProfileStructure.SURFACE, geometry = g2, next = 3L)
        val train4 = Train(
            id = TrainID.of(1),
            name = "T4",
            cars = 3,
            position = TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 2600L),
            movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(e2), end = 1000L),
        )
        val w4 = makeWorld(net4, listOf(train4), trafficControl = false, blockSections = false, stationCount = 1)
        val arr4 = RouteFollowingEngine.arrived(w4, train4)
        assertEquals(TrainCorePosition(TrackTraversal(e2, TrackEdgeDirection.FORWARD), 1000L), arr4.position)
        assertTrue(arr4.trailEdges.isEmpty())
        assertEquals(listOf("2+[0..1000]"), RouteNeedsEngine.bodyStretches(net4, arr4).map { fmtStretch(it) })

        // Decision 2205: replacePlatform onto a different edge cuts both edges anew
        val net5 = RailwayNetworkEngine.RailwayNetwork()
        val p5a = net5.addNode(WorldCoordinate(0L, 0L, 0L), next = 2L)
        val p5b = net5.addNode(WorldCoordinate(3000L, 0L, 0L), next = 3L)
        val p5c = net5.addNode(WorldCoordinate(6000L, 0L, 0L), next = 4L)
        val gp1 = TrackGeometry.of(net5.node(p5a)!!.position, net5.node(p5b)!!.position)!!
        val gp2 = TrackGeometry.of(net5.node(p5b)!!.position, net5.node(p5c)!!.position)!!
        val ep1 = net5.addEdge(p5a, p5b, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, TrackProfileStructure.SURFACE, geometry = gp1, next = 2L)
        val ep2 = net5.addEdge(p5b, p5c, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, TrackProfileStructure.SURFACE, geometry = gp2, next = 3L)
        val bare = net5.spans(ep1, 3000L)
        net5.addPlatform(TrackPlatform(1L, ep1, 500L, 1500L))
        assertEquals(5, net5.spans(ep1, 3000L).size)
        net5.replacePlatform(0, TrackPlatform(1L, ep2, 500L, 1500L))
        assertEquals(bare, net5.spans(ep1, 3000L))
        assertEquals(5, net5.spans(ep2, 3000L).size)
        assertEquals(net5.workOutFouling(), net5.foulingSpans)
    }

    // endregion

    // region 4. Targeted RouteFollowing & RouteNeeds Branch Coverage

    @Test
    fun routeFollowingStandsAgainstLineDepotLeadAndIncomingChecks() {
        val net = buildRoutingNetwork()
        val line = RouteFollowingEngine.ServiceLineSummary(
            id = 1L,
            stops = listOf(StationID(1L), StationID(2L), StationID(3L)),
            trains = listOf(TrainID.of(1), TrainID.of(2)),
            depots = listOf(StationID(1L)),
            runs = listOf(RouteFollowingEngine.LineRunSummary()),
        )
        val pullOut = Train(
            id = TrainID.of(1),
            name = "PullOut",
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(8), TrackEdgeDirection.FORWARD), 2500L),
            movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(TrackEdgeID.edge(1), TrackEdgeID.edge(2)), end = 2500L),
            timetable = listOf(
                ScheduledStop(StationID(1L), GameTime(0L), GameTime(60L)),
                ScheduledStop(StationID(3L), GameTime(600L), GameTime(660L)),
            ),
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            isDeadheading = true,
        )
        val incoming = Train(
            id = TrainID.of(2),
            name = "Returning",
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(2), TrackEdgeDirection.BACKWARD), 1000L),
            movement = TrainCoreMovement(rate = 100L),
            timetable = listOf(
                ScheduledStop(StationID(3L), GameTime(0L), GameTime(60L)),
                ScheduledStop(StationID(1L), GameTime(500L), GameTime(560L)),
            ),
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            isDeadheading = true,
        )
        val world = RouteNeedsEngine.World(
            network = net,
            trains = listOf(pullOut, incoming),
            lines = listOf(line),
            stations = mapOf(StationID(1L) to true, StationID(2L) to false, StationID(3L) to false),
            isTrafficControlEnabled = true,
            blockSections = true,
            clockNow = GameTime(100L),
        )
        val memo = RouteNeedsEngine.DirectionMemo()
        val envs = RouteFollowingEngine.authorityEnvelopes(world, pullOut)
        val ops = object : RouteNeedsEngine.Ops {
            override fun oneWayAgainst(line: RouteFollowingEngine.ServiceLineSummary, length: Long): Set<TrackTraversal> =
                setOf(TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD))

            override fun plannedEdges(line: RouteFollowingEngine.ServiceLineSummary, length: Long): Set<TrackEdgeID> =
                setOf(TrackEdgeID.edge(2), TrackEdgeID.edge(3))
        }
        assertTrue(RouteFollowingEngine.standsAgainstTheLine(world, pullOut, envs, authority = 3000L, memo = memo, ops = ops))
        assertFalse(RouteFollowingEngine.standsAgainstTheLine(world, pullOut, envs, authority = envs.length, memo = memo, ops = ops))
        assertTrue(RouteFollowingEngine.depotHasIncoming(world, StationID(1L), except = TrainID.of(1), ops = ops))
        assertTrue(RouteFollowingEngine.standsOnDepotLead(world, pullOut, envs, authority = 2000L, memo = memo, ops = ops))
        // Without incoming train and with a pending run within lookahead, depotHasIncoming is false
        val idleAtSt2 = Train(
            id = TrainID.of(2),
            name = "Idle",
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD), 1500L),
            movement = TrainCoreMovement(rate = 100L, end = 1500L),
            execution = null,
        )
        val worldIdle = world.copy(trains = listOf(pullOut, idleAtSt2))
        assertTrue(RouteFollowingEngine.depotHasIncoming(worldIdle, StationID(1L), except = TrainID.of(1), ops = ops))
        val opsWithRun = object : RouteNeedsEngine.Ops {
            override fun pendingRunStarts(
                line: RouteFollowingEngine.ServiceLineSummary,
                from: StationID,
                paths: RouteNeedsEngine.PathMemo,
            ): List<Long> = listOf(500L)
        }
        assertFalse(RouteFollowingEngine.depotHasIncoming(worldIdle, StationID(1L), except = TrainID.of(1), ops = opsWithRun))
    }

    /** Decision 2565, as `TrafficControlCatchUpTests.testALateTrainSentAnotherWayMakesUpTimeToo`. */
    @Test
    fun aLateTrainOfRealRunsSentAnotherWayMakesUpTime() {
        val late = Train(
            id = TrainID.of(1),
            name = "Late",
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD), 1000L),
            movement = TrainCoreMovement(rate = 100L),
            timetable = listOf(
                ScheduledStop(StationID(1L), GameTime(0L), GameTime(60L)),
                ScheduledStop(StationID(3L), GameTime(240L), GameTime(300L)),
            ),
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
        )
        val way = RouteNeedsEngine.TrainPath(listOf(TrackTraversal(TrackEdgeID.edge(2), TrackEdgeDirection.FORWARD)), end = 2000L, distance = 9000L)
        val world = RouteNeedsEngine.World(network = RailwayNetworkEngine.RailwayNetwork(), trains = listOf(late), blockSections = true, clockNow = GameTime(200L))
        fun scheduled(world: RouteNeedsEngine.World, real: Boolean): Pair<Long, Long> {
            var given: Pair<Long, Long>? = null
            val ops = object : RouteNeedsEngine.Ops {
                override fun followsRealTimetable(train: Train) = real
                override fun runOf(train: Train, length: Long, scheduled: Long, timetabled: Long) = null.also { given = scheduled to timetabled }
            }
            RouteNeedsEngine.rerouted(world, late, way, 1, 0L, ops)
            return requireNotNull(given)
        }
        // The timetable gives 180 seconds; 40 are left.
        assertEquals(180L to 180L, scheduled(world, real = false))
        assertEquals(40L to 180L, scheduled(world, real = true))
        assertEquals(180L to 180L, scheduled(world.copy(blockSections = false), real = true))
        assertEquals(40L to 180L, scheduled(world.copy(realisticOperation = true), real = false))
    }

    @Test
    fun routeNeedsDepartureAdmissionDetourCacheAndClockResettling() {
        // Build a clean double-berth station loop spaced 400 units apart (> 256 trackSpacing, zero fouling)
        val net = RailwayNetworkEngine.RailwayNetwork()
        val n1 = net.addNode(WorldCoordinate(0L, 0L, 0L), next = 2L)
        val n2 = net.addNode(WorldCoordinate(4000L, 0L, 0L), next = 3L)
        val n3 = net.addNode(WorldCoordinate(12_000L, 0L, 0L), next = 4L)
        val n4 = net.addNode(WorldCoordinate(16_000L, 0L, 0L), next = 5L)
        val n5 = net.addNode(WorldCoordinate(12_000L, 400L, 0L), next = 6L)
        val n6 = net.addNode(WorldCoordinate(16_000L, 400L, 0L), next = 7L)
        fun addS(a: TrackNodeID, b: TrackNodeID, next: Long): TrackEdgeID {
            val g = TrackGeometry.of(net.node(a)!!.position, net.node(b)!!.position)!!
            return net.addEdge(a, b, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, TrackProfileStructure.SURFACE, geometry = g, next = next)
        }
        val e1 = addS(n1, n2, next = 2L) // 4000
        val e2 = addS(n2, n3, next = 3L) // 8000 (main)
        val e3 = addS(n3, n4, next = 4L) // 4000 (platform 3A)
        val e4 = addS(n2, n5, next = 5L) // ~8010 (branch, slope 400/8000 = 1/20 <= 1/16)
        val e5 = addS(n5, n6, next = 6L) // 4000 (platform 3B, 400 units clear of e3)
        net.addPlatform(TrackPlatform(2L, e1, 500L, 2500L))
        net.addPlatform(TrackPlatform(3L, e3, 500L, 2500L))
        net.addPlatform(TrackPlatform(3L, e5, 500L, 2500L))

        val line = RouteFollowingEngine.ServiceLineSummary(
            id = 1L,
            stops = listOf(StationID(2L), StationID(3L)),
            trains = listOf(TrainID.of(1), TrainID.of(2)),
            runs = listOf(RouteFollowingEngine.LineRunSummary()),
        )
        val blocker = Train(
            id = TrainID.of(1),
            name = "Blocker",
            position = TrainCorePosition(TrackTraversal(e3, TrackEdgeDirection.FORWARD), 2500L),
            movement = TrainCoreMovement(rate = 100L, end = 2500L),
            timetable = listOf(
                ScheduledStop(StationID(3L), GameTime(0L), GameTime(60L)),
                ScheduledStop(StationID(2L), GameTime(500L), GameTime(560L)),
            ),
            execution = ServiceDwellExecution.WaitingAtStop(0, 0L),
        )
        val candidate = Train(
            id = TrainID.of(2),
            name = "Cand",
            position = TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 2500L),
            movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(e2, e3), end = 2500L),
            timetable = listOf(
                ScheduledStop(StationID(2L), GameTime(0L), GameTime(60L)),
                ScheduledStop(StationID(3L), GameTime(500L), GameTime(560L)),
            ),
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
        )
        val aAudit = RouteNeedsEngine.AnswerAudit()
        val world = RouteNeedsEngine.World(
            network = net,
            trains = listOf(blocker, candidate),
            lines = listOf(line),
            stations = mapOf(StationID(2L) to false, StationID(3L) to false),
            isTrafficControlEnabled = true,
            blockSections = false,
            clockNow = GameTime(100L),
            answerAudit = aAudit,
        )
        val memo = RouteNeedsEngine.DirectionMemo()
        val blockedCover = RouteResourcesEngine.cover(
            net,
            listOf(RouteResourcesEngine.TrackStretch(TrackTraversal(e3, TrackEdgeDirection.FORWARD), 1500L, 2500L)),
        )
        val noDetourOps = object : RouteNeedsEngine.Ops {
            override fun pathAvoidingBlocked(
                from: TrainCorePosition,
                toStation: StationID,
                length: Long,
                avoiding: RouteNeedsEngine.BlockedTrack,
                refused: MutableList<RouteResourcesEngine.TrackCover>?,
                forbids: ((TrackTraversal) -> Boolean)?,
            ): RouteNeedsEngine.TrainPath? {
                refused?.add(blockedCover)
                return null
            }
        }
        // First departure attempt searches detour, finds none, records NoDetour + HeldDeparture witness
        val firstRes = RouteNeedsEngine.reservingDeparture(world, candidate, memo, noDetourOps)
        assertEquals(RouteNeedsEngine.Reserving.Held(TrainID.of(1)), firstRes)
        assertEquals(1, aAudit.detoursSearched)
        assertNotNull(memo.noDetours[TrainID.of(2)])
        assertNotNull(memo.heldDepartures[TrainID.of(2)])

        // Second attempt hits stillHolder + stillHasNoDetour caches without searching again
        val secondRes = RouteNeedsEngine.reservingDeparture(world, candidate, memo, noDetourOps)
        assertEquals(RouteNeedsEngine.Reserving.Held(TrainID.of(1)), secondRes)
        assertEquals(1, aAudit.heldNotAsked)
        assertTrue(aAudit.detoursNotSearched >= 1)

        // Alternative detour granted along e4 -> e5 (non-fouling berth 3B)
        val detourPath = RouteNeedsEngine.TrainPath(
            traversals = listOf(
                TrackTraversal(e4, TrackEdgeDirection.FORWARD),
                TrackTraversal(e5, TrackEdgeDirection.FORWARD),
            ),
            end = 2500L,
            distance = 12_010L,
        )
        val detourOps = object : RouteNeedsEngine.Ops {
            override fun pathAvoidingBlocked(
                from: TrainCorePosition,
                toStation: StationID,
                length: Long,
                avoiding: RouteNeedsEngine.BlockedTrack,
                refused: MutableList<RouteResourcesEngine.TrackCover>?,
                forbids: ((TrackTraversal) -> Boolean)?,
            ): RouteNeedsEngine.TrainPath = detourPath
        }
        val detourMemo = RouteNeedsEngine.DirectionMemo()
        val grantedDetour = RouteNeedsEngine.reservingDeparture(world, candidate, detourMemo, detourOps)
        assertTrue(grantedDetour is RouteNeedsEngine.Reserving.Granted)
        val grantedTrain = (grantedDetour as RouteNeedsEngine.Reserving.Granted).train
        assertEquals(listOf(e4, e5), grantedTrain.movement.edges)

        // Wrong-line counterflow move past standing spare train (takingFreeBerthPastStandingTrain)
        val spareBlocker = blocker.copy(execution = null)
        val worldSpare = world.copy(
            trains = listOf(spareBlocker, candidate.copy(execution = ServiceDwellExecution.WaitingAtStop(0, 0L))),
            lines = emptyList(),
        )
        val counterflow = RouteNeedsEngine.takingFreeBerthPastStandingTrain(
            worldSpare,
            candidate,
            stop = 1,
            cycle = 0L,
            memo = RouteNeedsEngine.DirectionMemo(),
            ops = detourOps,
        )
        assertNotNull(counterflow)
        assertEquals(listOf(e4, e5), counterflow!!.movement.edges)

        // Turn owed holds a granted departure
        val turnOps = object : RouteNeedsEngine.Ops {
            override fun pathAvoidingBlocked(
                from: TrainCorePosition,
                toStation: StationID,
                length: Long,
                avoiding: RouteNeedsEngine.BlockedTrack,
                refused: MutableList<RouteResourcesEngine.TrackCover>?,
                forbids: ((TrackTraversal) -> Boolean)?,
            ): RouteNeedsEngine.TrainPath = detourPath

            override fun turnOwed(granted: Train, memo: RouteNeedsEngine.DirectionMemo): TrainID = TrainID.of(9)
        }
        val heldByTurn = RouteNeedsEngine.reservingDeparture(world, candidate, RouteNeedsEngine.DirectionMemo(), turnOps)
        assertEquals(RouteNeedsEngine.Reserving.Held(TrainID.of(9)), heldByTurn)

        // Listed departures takes first available entry in list order
        val listedOps = object : RouteNeedsEngine.Ops {
            override fun listedDepartures(candidate: Train, paths: RouteNeedsEngine.PathMemo): List<Train> =
                listOf(candidate, RouteNeedsEngine.followPath(detourPath, candidate))
        }
        val listedRes = RouteNeedsEngine.takingDeparture(world, candidate, RouteNeedsEngine.DirectionMemo(), listedOps)
        assertTrue(listedRes is RouteNeedsEngine.Reserving.Granted)

        // isLineEnd, isDueToLeave, and keptHolders re-settling when clock advances
        assertTrue(RouteNeedsEngine.isLineEnd(world, StationID(2L)))
        assertTrue(RouteNeedsEngine.isLineEnd(world, StationID(3L)))
        assertFalse(RouteNeedsEngine.isLineEnd(world, StationID(4L)))
        val dueOps = object : RouteNeedsEngine.Ops {
            override fun departureDue(train: Train): GameTime = GameTime(120L)
        }
        assertFalse(RouteNeedsEngine.isDueToLeave(world, blocker, dueOps))
        assertTrue(RouteNeedsEngine.isDueToLeave(world.copy(clockNow = GameTime(120L)), blocker, dueOps))

        // Decision 877: keptHolders re-settles when readsTheTime == true and clock advances
        val hAudit = RouteNeedsEngine.HolderAudit()
        val deadheadFollower = candidate.copy(
            id = TrainID.of(3),
            isDeadheading = true,
            reservation = listOf(TrackResource.Node(n1)),
        )
        val wTime1 = world.copy(
            trains = listOf(blocker, deadheadFollower),
            clockNow = GameTime(100L),
            holderAudit = hAudit,
        )
        val memoTime = RouteNeedsEngine.DirectionMemo()
        val th1 = RouteNeedsEngine.trackHolders(wTime1, memoTime, dueOps)
        assertTrue(th1.readsTheTime)
        assertTrue(th1.released[TrainID.of(3)].orEmpty().isEmpty())
        val th2 = RouteNeedsEngine.trackHolders(wTime1.copy(clockNow = GameTime(120L)), memoTime, dueOps)
        assertEquals(1, hAudit.settledAgain)
        assertEquals(listOf(GameTime(120L)), hAudit.staleClaims)
        assertTrue(TrainID.of(1) in th2.released[TrainID.of(3)].orEmpty())
    }

    @Test
    fun routeNeedsOpposingApproachCutOffKeptStandingAndInterop() {
        // Long-leg follower on a 1_000_000 edge (> 896k approachReach)
        val bigNet = RailwayNetworkEngine.RailwayNetwork()
        val a = bigNet.addNode(WorldCoordinate(0L, 0L, 0L), next = 2L)
        val b = bigNet.addNode(WorldCoordinate(1_000_000L, 0L, 0L), next = 3L)
        val c = bigNet.addNode(WorldCoordinate(1_100_000L, 0L, 0L), next = 4L)
        val g1 = TrackGeometry.of(bigNet.node(a)!!.position, bigNet.node(b)!!.position)!!
        val g2 = TrackGeometry.of(bigNet.node(b)!!.position, bigNet.node(c)!!.position)!!
        val e1 = bigNet.addEdge(a, b, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, TrackProfileStructure.SURFACE, geometry = g1, next = 2L)
        val e2 = bigNet.addEdge(b, c, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, TrackProfileStructure.SURFACE, geometry = g2, next = 3L)

        val follower = Train(
            id = TrainID.of(1),
            name = "OpposingLong",
            position = TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 1000L),
            movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(e2), end = 50_000L),
            reservation = listOf(TrackResource.Node(a)), // partial reservation => following!
        )
        val cand = Train(
            id = TrainID.of(2),
            name = "CandOpp",
            position = TrainCorePosition(TrackTraversal(e2, TrackEdgeDirection.BACKWARD), 50_000L),
            movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(e1), end = 950_000L),
        )
        val world = makeWorld(bigNet, listOf(follower, cand), trafficControl = true, blockSections = true, stationCount = 1)
        val memo = RouteNeedsEngine.DirectionMemo()
        assertTrue(RouteNeedsEngine.standsOnTheBerth(follower, cand))
        val stretches = RouteNeedsEngine.routeStretches(bigNet, cand).stretches
        assertEquals(TrainID.of(1), RouteNeedsEngine.opposingApproachCutOff(world, cand, stretches, memo))

        // Decision 2565: 8.6 km shared the other way, less than approachReach, but more than 4 km of it single track.
        val longNet = RailwayNetworkEngine.RailwayNetwork()
        val nodes = listOf(0L, 900_000L, 1_400_000L, 1_500_000L).mapIndexed { i, x -> longNet.addNode(WorldCoordinate(x, 0L, 0L), next = i + 2L) }
        val (f0, f1, f2) = nodes.zipWithNext().mapIndexed { i, (from, to) ->
            val geometry = TrackGeometry.of(longNet.node(from)!!.position, longNet.node(to)!!.position)!!
            longNet.addEdge(from, to, TrackClearanceCurve.Straight, TrackProfile.UNIFORM, TrackProfileStructure.SURFACE, geometry = geometry, next = i + 2L)
        }
        val coming = follower.copy(
            position = TrainCorePosition(TrackTraversal(f0, TrackEdgeDirection.FORWARD), 1000L),
            movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(f1, f2), end = 50_000L),
            reservation = listOf(TrackResource.Node(nodes[0])),
        )
        val leaving = cand.copy(
            position = TrainCorePosition(TrackTraversal(f2, TrackEdgeDirection.BACKWARD), 50_000L),
            movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = listOf(f1), end = 400_000L),
        )
        val longWorld = makeWorld(longNet, listOf(coming, leaving), trafficControl = true, blockSections = true, stationCount = 1)
        fun cutOff(crosses: Boolean, single: Set<TrackEdgeID>, realistic: Boolean = false) = RouteNeedsEngine.opposingApproachCutOff(
            longWorld.copy(realisticOperation = realistic),
            leaving,
            RouteNeedsEngine.routeStretches(longNet, leaving).stretches,
            RouteNeedsEngine.DirectionMemo(),
            object : RouteNeedsEngine.Ops {
                override fun crossesAtLoops(candidate: Train) = crosses
                override fun singleTrack(paths: RouteNeedsEngine.PathMemo) = single
            },
        )
        assertEquals(TrainID.of(1), cutOff(crosses = true, single = setOf(f0, f1, f2)))
        assertNull(cutOff(crosses = true, single = setOf(f0, f1, f2), realistic = true))
        assertNull(cutOff(crosses = true, single = setOf(f0)))
        assertNull(cutOff(crosses = false, single = setOf(f0, f1, f2)))

        // followerWaitsInTheWay & keptStanding
        val envelopes = RouteFollowingEngine.authorityEnvelopes(world, follower)
        // Without onward path onto e1, e2's 50k stretch has no intermediate 96k block boundary beyond e2's start -> false
        assertFalse(RouteNeedsEngine.followerWaitsInTheWay(world, follower, cand, StationID(1L), envelopes))
        val onwardOps = object : RouteNeedsEngine.Ops {
            override fun pathMemoized(
                from: TrainCorePosition,
                toStation: StationID,
                length: Long,
                paths: RouteNeedsEngine.PathMemo,
            ): RouteNeedsEngine.TrainPath = RouteNeedsEngine.TrainPath(
                traversals = listOf(TrackTraversal(e1, TrackEdgeDirection.BACKWARD)),
                end = 1000L,
                distance = 999_000L,
            )
        }
        // With onward path sharing e1 backward all the way to shared == 0 -> true
        assertTrue(RouteNeedsEngine.followerWaitsInTheWay(world, follower, cand, StationID(1L), envelopes, ops = onwardOps))
        val stuck = follower.copy(
            id = TrainID.of(3),
            execution = ServiceDwellExecution.TravellingToStop(0, 0L),
            reservation = listOf(TrackResource.Node(a)),
        )
        val wStuck = world.copy(trains = listOf(cand, stuck))
        val ks = RouteNeedsEngine.keptStanding(wStuck, cand, RouteFollowingEngine.occupied(bigNet, cand), RouteNeedsEngine.DirectionMemo())
        assertEquals(1, ks.size)

        // Interop between RouteResourcesEngine.TrackStretch and decision 2180's TrackStretch
        val s = RouteResourcesEngine.TrackStretch(TrackTraversal(e1, TrackEdgeDirection.BACKWARD), 100L, 500L)
        assertEquals(s, RouteResourcesEngine.TrackStretch.fromReservationStretch(s.toReservationStretch()))

        // RailwayNetworkEngine.TrackEdgePlan & TrackEdge.maximumGrade
        val plan = RailwayNetworkEngine.TrackEdgePlan(from = a, to = b, mountain = true)
        assertTrue(plan.mountain)
        assertEquals(TrackProfile.MAXIMUM_GRADE, bigNet.edge(e1)!!.maximumGrade)
    }

    // endregion
}

package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineDepotEngine as Depot
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning as Planning
import io.github.a91453.railwaygame.RealLineAcquisitionEngine as Engine
import io.github.a91453.railwaygame.RealLineAcquisitionGeometry as Geometry
import io.github.a91453.railwaygame.RealLineAcquisitionLaying as Laying
import io.github.a91453.railwaygame.RealLineAcquisitionBuild as Build
import io.github.a91453.railwaygame.RealLineAcquisitionOffers as Offers
import io.github.a91453.railwaygame.RealLineAcquisitionRoutes as Routes
import io.github.a91453.railwaygame.RealLineAcquisitionStations as Stations
import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import org.junit.Assert.assertTrue
import java.io.File
import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class RealLineAcquisitionEngineTest {
    @Test fun swift644JoiningRingAndMountainCrossings() {
        val output = buildString {
            val stops = listOf("A", "B", "C", "D")
            for (n in 0 until 64) {
                val full = RealLineJoiningEngine.LineRuns(stops, mapOf("A" to n % 8))
                val held = RealLineJoiningEngine.overnightOnOwnTrack(full, stops, mapOf("D" to n % 3 + 1), n % 2)
                appendLine(stops.joinToString(",") { (held[it] ?: 0).toString() })
                val count = n % 5 + 3
                val platforms = (0 until count).associateWith { i ->
                    List(2) { j -> TrackPlatform(i + 1L, TrackEdgeID(i * 10 + j + 1L), 100, 5100) }
                }
                val id = if (n % 2 == 0) "krtc:C" else "jrwest:O"
                for (p in Routes.forLine(id, platforms, count, true, emptyList(), emptyList(), null, emptyList())) {
                    appendLine("${p.from} ${p.to} ${p.platform.edge.number}")
                }
                val path = Geometry.Path(listOf(CatalogWorldVector(0.0, 0.0), CatalogWorldVector(100000.0, 80000.0),
                    CatalogWorldVector(0.0, 80000.0), CatalogWorldVector(100000.0, n * 1000.0)))
                for ((a, b) in Geometry.zigzagCrossings(path)) appendLine("${a.toInt()} ${b.toInt()}")
            }
        }
        assertEquals("984820a184e92d793bf7944102dffc9f5cb519c34f80c5f224cec56b7ecda7f9", sha(output.toByteArray()))
    }

    /** Decision 2580: as iOS's `relayGentler`; Kotlin once took the fast trains' stretches for a part of the `else`. */
    @Test fun steepStretchesKeepTheFastTrainsWhereASecondTrackCannotBeLaid() {
        fun limit(at: Int) = listOf(Geometry.GradeLimit(at.toDouble()..at + 1.0, 0.9))
        val main = limit(0)
        val express = limit(30)
        assertEquals(main + limit(10) + limit(20) + express, Laying.steepStretches(main, listOf(limit(10), limit(20)), express))
        assertEquals("the second tracks' only are left out", main + express, Laying.steepStretches(main, listOf(limit(10), null), express))
        assertEquals(main + express, Laying.steepStretches(main, emptyList(), express))
        assertEquals(emptyList<Geometry.GradeLimit>(), Laying.steepStretches(emptyList(), listOf(null), emptyList()))
    }

    @Test fun geographicBranchContinuesFromPurchasedDoubleTrack() {
        val world = GameWorld(CatalogWorldBounds(800000, 800000), GameEconomy(Money(100_000_000_000)))
        world.geoAnchor = GeoAnchor.create(250000000, 1210000000)
        val host = Engine.RealBranchLine("V", "Host", "主線", listOf("A", "濱海沙崙"), "ntdlrt")
        val branch = Engine.RealBranchLine("VB", "Branch", "支線", listOf("濱海沙崙", "B"), "ntdlrt", host.id, leavesALine = true)
        fun geo(line: Engine.RealBranchLine, start: Double): Planning.Geography {
            val shape = listOf(Depot.Geo(25.0, start), Depot.Geo(25.0, start + 0.02))
            val run = LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(600, 600), LineRunsEngine.LineRunTime(900, 900)))
            return Planning.Geography(line.stops.mapIndexed { i, name -> name to Planning.GeographicStop(shape[i], 2, name) }.toMap(),
                shape, Planning.Timetable(listOf(Planning.Call(run, false, "", "")), mapOf(line.stops.last() to 1), mapOf(line.stops.last() to 100L)),
                line.english, { "${line.english} $it" }, { StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 100) },
                { 0.0 }, { false }, fullStops = line.stops)
        }
        val offered = Planning.offer(world, host, FlatMap, geo(host, 120.98))
        val plan = requireNotNull(offered.acquisition) { "${offered.problem} ${offered.error}" }
        val bought = (Build.build(plan, world, FlatMap) as GameErrorOutcome.Done).value.world
        val next = geo(branch, 121.0)
        val joined = requireNotNull(Planning.drawing(bought, branch, next, Offers.Options(joining = true)))
        assertEquals(host.id, joined.joins?.line)
        val offer = Planning.offer(bought, branch, FlatMap, next)
        val purchase = requireNotNull(offer.acquisition) { "${offer.problem} ${offer.error}" }
        assertEquals(host.id, purchase.joins?.line)
        val result = (Build.build(purchase, bought, FlatMap) as GameErrorOutcome.Done).value.world
        assertEquals(3, result.stations.size)
        assertEquals(2, result.acquisitions.size)
    }

    @Test fun spiralSeparatesThreePassagesAndHonoursAnEarlierLeg() {
        val self = listOf(10000.0 to 60000.0, 60000.0 to 110000.0)
        val tiers = Laying.zigzagTiers(self, listOf(10000.0 to -100.0), Geometry.LevelRise(0), 500.0, 0.066)
        assertEquals(listOf(400.0, 900.0, 1400.0), tiers.map { it.from })
        assertTrue(tiers.all { it.from == it.to })
        assertTrue(Laying.zigzagTiers(emptyList(), listOf(10000.0 to 500.0), Geometry.LevelRise(0), 500.0, 0.066).isEmpty())
    }

    @Test fun purchaseRingWithDepot() {
        val world = GameWorld(CatalogWorldBounds(800000, 800000), GameEconomy(Money(100_000_000_000)))
        world.geoAnchor = GeoAnchor.create(250000000, 1210000000)
        val shape = List(96) { i ->
            val angle = i * Math.PI / 48
            Depot.Geo(25.0 + 0.014 * kotlin.math.cos(angle), 121.0 + 0.015 * kotlin.math.sin(angle))
        }
        val names = listOf("A", "B", "C", "D")
        val line = Engine.RealBranchLine("C", "Circle", "環線", names, "krtc", isRing = true)
        val stationData = names.mapIndexed { i, n -> n to Planning.GeographicStop(shape[(i * 24 + 12) % 96], 2, n) }.toMap()
        val times = List(5) { i -> LineRunsEngine.LineRunTime(600L + i * 900, 600L + i * 900) }
        val run = LineRunsEngine.LineRun(0, 0, times, way = EmptyRunPlatRingDirection.INNER)
        val site = Depot.Site(line.id, "Yard", "機廠", shape[0],
            Depot.Yard(Depot.Geo(25.020, 121.001), Depot.Geo(25.025, 121.001)), 2, null, false)
        val geo = Planning.Geography(stationData, shape, Planning.Timetable(
            listOf(Planning.Call(run, false, "", "")), mapOf("A" to 1), emptyMap()),
            "Circle", { "Circle Train $it" }, { StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 100) },
            { 0.0 }, { false }, depots = listOf(site))
        val offer = Planning.offer(world, line, FlatMap, geo)
        val plan = requireNotNull(offer.acquisition) { "${offer.problem} ${offer.error}" }
        assertEquals(4000L, plan.dailyRiders)
        assertEquals(8, plan.platforms.size)
        assertEquals(2, plan.depot?.platforms?.size)
        assertEquals(true, plan.ring)
        assertTrue(world.network.edges.isEmpty())
    }

    @Test fun mountainSwitchbackUsesOneSharedTurnout() {
        val a = CatalogWorldVector(50000.0, 100000.0)
        val b = CatalogWorldVector(200000.0, 100000.0)
        val c = CatalogWorldVector(70000.0, 115000.0)
        val z = requireNotNull(Geometry.zigzag(listOf(listOf(a, b), listOf(c, b)), listOf(a, b, c), setOf(1),
            listOf(4000.0, 4000.0, 4000.0)))
        assertEquals(listOf(0, 0, 1), z.legs)
        assertEquals(z.paths.first().point(z.turnouts.single()).plan, z.paths.last().points.first().plan)
        assertEquals(5920.0, z.at[1] - z.turnouts.single(), 0.001)
        val axis = Geometry.Path(listOf(CatalogWorldVector(0.0, 0.0), CatalogWorldVector(80000.0, 0.0)))
        val crossing = Geometry.Path(listOf(CatalogWorldVector(20000.0, -5000.0), CatalogWorldVector(20000.0, 5000.0)))
        assertEquals(listOf(20000.0 to 5000.0), Geometry.zigzagCrossings(axis, crossing))
        assertTrue(Geometry.zigzagCrossings(axis).isEmpty())
    }

    @Test fun ringTracedDepotSlidesItsCrossoverWithoutMovingItsTurnout() {
        val site = Laying.Site("A", 80000.0, -1.0, 2560.0, tracedWay = 1.0)
        val sites = Laying.Sites(listOf(site), 200000.0, emptyList())
        val placed = Laying.ringTurnouts(sites, listOf(71000.0..77000.0)).single()
        assertEquals(listOf(66520.0, 69080.0, 80000.0, 81920.0, 84480.0), placed.marks)
        assertTrue(Laying.ringTurnouts(sites, listOf(79000.0..81000.0)).isEmpty())
    }

    @Test fun sharedBranchLeavesAtTheHostNode() {
        val path = Geometry.Path(listOf(CatalogWorldVector(50000.0, 20000.0), CatalogWorldVector(230000.0, 20000.0)))
        val node = WorldCoordinate(50000, 20000, 50)
        val direction = CatalogWorldVector(1.0, 0.0)
        val join = Geometry.Join(node, direction, 2)
        val direct = Geometry.joinedPath(path, join, listOf(CatalogWorldVector(250000.0, 20000.0)), false) { false }
        val swing = Geometry.joinedPath(path, join, listOf(CatalogWorldVector(250000.0, 20000.0)), false) { true }
        assertEquals(node.plan, direct.points.first().plan)
        assertEquals(node.plan, swing.points.first().plan)
        assertEquals(20000.0, direct.points[1].y, 0.0)
        assertEquals(18848.0, swing.points[3].y, 0.0)
        val split = Geometry.joinedPath(path, join.copy(split = swing), emptyList(), false) { error("Already split") }
        assertTrue(split === swing)
    }

    @Test fun swift644ThroatTables() {
        fun loops(values: List<Engine.Loop>) = values.joinToString(",") { "${it.offset.toInt()}/${it.level}/${it.second}" }
        val rows = buildString {
            for ((key, t) in Stations.declared) {
                val form = when {
                    t.endsHere -> "end"
                    t.scissors -> "tail"
                    t.attached == null -> "single"
                    else -> "both"
                }
                appendLine(listOf(key.first, key.second, form, t.deepest, t.attachedLevel ?: 0, loops(t.sides),
                    loops(t.attached.orEmpty())).joinToString("|"))
            }
        }
        assertEquals("a54d32687b3750dd9a36fe8fcdcc825bfa6b3b71771e40b5815d54095a443075", sha(rows.toByteArray()))
    }

    @Test fun everyScissorsEndHasTwoPlatformsAndOneDiamond() {
        for ((key, throat) in Stations.declared.filterValues { it.scissors }) for (first in listOf(false, true)) {
            val names = if (first) listOf(key.second, "B") else listOf("A", key.second)
            val system = key.first.substringBefore(':')
            val line = Engine.RealBranchLine(key.first.substringAfter(':'), "", "", names, if (system == "tra") "tra_sched" else system)
            val stations = names.mapIndexed { i, name ->
                Stations.Data(CatalogWorldVector(120000.0 + i * 300000, 40000.0), 1, throat = throat.takeIf { name == key.second })
            }
            val layout = Stations.LayoutInput(line, stations, true, true, false)
            val path = Geometry.Path(listOf(CatalogWorldVector(0.0, 40000.0), CatalogWorldVector(540000.0, 40000.0)))
            val positions = requireNotNull(layout.positions(path, false)) { key.toString() }
            val connections = Laying.Connections(first = positions.first().scissors?.join, last = positions.last().scissors?.join)
            val junctions = requireNotNull(Laying.junctions(layout, positions, emptySet(), connections))
            val tracks = requireNotNull(Laying.tracks(layout, path, positions, junctions, false, emptyList(), 0.025,
                Geometry.LevelRise(0)) { null }) { "$key first=$first" }
            val platforms = tracks.platforms.filter { it.stop == names.indexOf(key.second) }
            assertEquals(2 + throat.attached.orEmpty().size, platforms.size)
            val diagonal = tracks.pieces.single { it.crossings == listOf(1) }
            assertEquals(1, diagonal.start?.piece)
            assertEquals(0, diagonal.end?.piece)
            for (piece in tracks.pieces) for (ref in listOfNotNull(piece.start, piece.end)) {
                assertTrue(ref.node in tracks.pieces[ref.piece].nodes.indices)
            }
        }
    }

    @Test fun swift644TurnbackSweep() {
        val output = buildString {
            appendLine(Stations.SCISSORS_LENGTH)
            for (n in 0 until 64) {
                val corner = CatalogWorldVector(100000.0, 0.0)
                val path = Geometry.Path(listOf(CatalogWorldVector(0.0, 0.0), corner, CatalogWorldVector(0.0, n * 200.0)))
                val w = Geometry.folded(path, listOf(corner to 4000.0), 512.0, 6400.0)
                if (w == null) appendLine("$n -") else {
                    val fold = w.folds.single()
                    appendLine(listOf(n, w.path.length.toInt(), w.stops.single().toInt(), fold.turnout.toInt(),
                        fold.onward.toInt(), w.path.points.size).joinToString(" "))
                }
            }
        }
        assertEquals("54f5ba42c8b183a65b0074b3451a04a70a4962523adabfc09e0c5024ee95d232", sha(output.toByteArray()))
    }

    @Test fun swift644ProjectionDepotAndScissors() {
        val frame = CatalogWorldFrame(CatalogGeoAnchor(250000000, 1210000000), CatalogWorldBounds(400000, 400000))
        val output = buildString {
            for (n in 0 until 64) {
                val p = frame.worldPosition(25 + n / 10000.0, 121 - n / 10000.0).plan
                val j = n * 640.0
                val marks = Depot.marks(j, 40 * Engine.METRE) + Depot.marks(j)
                appendLine("${p.x} ${p.y} " + marks.joinToString(",") { it.toInt().toString() })
                fun track(piece: Int) = Geometry.TrackPlan((0..1).map { i ->
                    Geometry.Node(CatalogPlanPoint(i * 3606L, n * i - 320L * piece), CatalogWorldVector(1.0, 0.0), (n + piece).toLong())
                }, listOf(0.0, 3606.0), emptyList())
                for (d in requireNotNull(Geometry.diagonals(track(0), track(1), 1, 0.0..3606.0))) {
                    val c = d.nodes[1]
                    appendLine("${c.x} ${c.y} ${c.z} ${d.crossings?.first() ?: -1}")
                    for (curve in d.curves) {
                        val (a, b) = curve as TrackClearanceCurve.Cubic
                        appendLine("${a.x} ${a.y} ${b.x} ${b.y}")
                    }
                }
            }
        }
        assertEquals("6b3a6b17162d1ebde95a449300b8d3ce1d4802f4e85934e9d46d4de8b6b53be3", sha(output.toByteArray()))
    }

    @Test fun geographicBranchBuildsWithoutManualDrawing() {
        val world = GameWorld(CatalogWorldBounds(400000, 400000), GameEconomy(Money(100_000_000_000)))
        val line = Engine.RealBranchLine("PINGXI", "Pingxi", "平溪線", listOf("A", "B"))
        val shape = listOf(Depot.Geo(25.0, 120.99), Depot.Geo(25.0, 121.01))
        val run = LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(600, 600), LineRunsEngine.LineRunTime(900, 900)))
        val geo = Planning.Geography(line.stops.mapIndexed { i, name -> name to Planning.GeographicStop(shape[i], 1, name) }.toMap(),
            shape, Planning.Timetable(listOf(Planning.Call(run, false, "", "")), mapOf("A" to 1), mapOf("B" to 100L)),
            "Pingxi", { "Pingxi Train $it" }, { StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 100) },
            { 0.0 }, { false })
        assertNull(Planning.drawing(world, line, geo, Offers.Options()))
        world.geoAnchor = GeoAnchor.create(250000000, 1210000000)
        val offer = Planning.offer(world, line, FlatMap, geo)
        val plan = requireNotNull(offer.acquisition) { "${offer.problem} ${offer.error}" }
        val bought = (Build.build(plan, world, FlatMap) as GameErrorOutcome.Done).value.world
        val original = requireNotNull(Planning.drawing(bought, line, geo, Offers.Options(whereItStood = true)))
        val beside = requireNotNull(Planning.drawing(bought, line, geo, Offers.Options()))
        val stop = original.layout.stations.first().point
        assertEquals(0.0, original.path.nearest(stop).away, 1.0)
        assertEquals(11 * Engine.METRE, beside.path.nearest(stop).away, 1.0)
        assertNull(Planning.drawing(bought, line, geo, Offers.Options(besideThrough = true)))
        val site = Depot.Site(line.id, "Test Yard", "試驗車庫", Depot.Geo(25.0, 121.013),
            Depot.Yard(Depot.Geo(25.0, 121.016), Depot.Geo(25.0, 121.022)), 2, "B", false)
        val yard = Planning.offer(world, line, FlatMap, geo.copy(depots = listOf(site),
            timetable = geo.timetable.copy(overnight = mapOf("B" to 1))))
        val purchase = requireNotNull(yard.acquisition) { "${yard.problem} ${yard.error}" }
        val depot = requireNotNull(purchase.depot)
        assertEquals(2, depot.platforms.size)
        assertTrue(purchase.trains.single().at in depot.platforms)
        assertTrue(world.network.nodes.isEmpty())
        assertEquals(2, plan.platforms.size)
        assertEquals(1, plan.trains.size)
        assertEquals(100L, plan.dailyRiders)
    }

    @Test fun ringClosesBothTracksAndAvoidsTheYard() {
        val stops = listOf(CatalogWorldVector(40000.0, 40000.0), CatalogWorldVector(180000.0, 40000.0),
            CatalogWorldVector(180000.0, 150000.0), CatalogWorldVector(40000.0, 150000.0))
        val depot = CatalogWorldVector(110000.0, 40000.0) to CatalogWorldVector(110000.0, 20000.0)
        val ring = requireNotNull(Geometry.ring(stops, stops, listOf(depot), 2000.0, null))
        assertEquals(listOf(3, 0, 1, 2), ring.order)
        val reverse = requireNotNull(Geometry.ring(stops, stops, listOf(depot.first to CatalogWorldVector(110000.0, 50000.0)), 2000.0, null))
        assertTrue(reverse.turned)
        val line = Engine.RealBranchLine("O", "Loop", "環線", ring.order.map { it.toString() }, "jrwest", isRing = true)
        val input = Stations.LayoutInput(line, ring.order.map { Stations.Data(stops[it], 2) }, false, false, false)
        val positions = requireNotNull(input.positions(ring.path, false))
        val junctions = Laying.Junctions(emptyList(), emptyList(), emptyList(), emptyList())
        val tracks = requireNotNull(Laying.ringTracks(ring, positions, junctions, Geometry.LevelRise(0), Geometry.LevelRise(0)))
        assertEquals(8, tracks.platforms.size)
        for (i in 0..1) {
            val seam = tracks.pieces[i + 2]
            val main = tracks.pieces[i]
            assertEquals(Build.NodeAt(i, main.nodes.lastIndex), seam.start)
            assertEquals(Build.NodeAt(i, 0), seam.end)
            assertEquals(main.nodes.last(), seam.nodes.first())
            assertEquals(main.nodes.first(), seam.nodes.last())
        }
    }

    private fun sha(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') }

    @Test fun swiftSource() {
        val source = generateSequence(File("").absoluteFile) { it.parentFile }
            .map { it.resolve("Sources/GamePresentation/RealLineAcquisition.swift") }.first { it.isFile }
        assertEquals("60a976706e6542a45b0ad5a030c47d1bd875c19641c853cb9b3a1588f18a2cbf", sha(source.readBytes()))
    }

    /** Decision 2493: the MTR's stations laid as an island are iOS's, name for name, each as the map pack writes it. */
    @Test fun hongKongIslandStationsMatchSwift() {
        fun file(path: String) = generateSequence(File("").absoluteFile) { it.parentFile }.map { it.resolve(path) }.first { it.isFile }.readText()
        val body = file("Sources/GamePresentation/RealLineAcquisition.swift")
            .substringAfter("static func islandStations(system: String, network: String) -> [String] {").substringBefore("default: []")
        val swift = Regex("""case "([^"]+)": \[([^\]]*)]""").findAll(body).associate { match ->
            match.groupValues[1] to Regex("\"([^\"]+)\"").findAll(match.groupValues[2]).map { it.groupValues[1] }.toList()
        }
        assertEquals(setOf("TCL", "SIL", "EAL_LMC", "TKL_LHP"), swift.keys)
        assertEquals(listOf("香港", "九龍", "奧運", "東涌"), swift["TCL"])
        val pack = file("RailwayGameApp/Resources/MapPacks/hongkong/hkmtr.json")
        val lines = Engine.overseasLines.filter { it.system == "hkmtr" }
        assertEquals(12, lines.size)
        for (rail in lines) {
            // The taiwanese table does not reach a metro's list.
            for (table in listOf(emptySet(), setOf("hkmtr|南昌"))) {
                assertEquals(rail.network, swift[rail.network].orEmpty(), rail.line(emptyList()).islandStations(table))
            }
        }
        for (name in swift.values.flatten()) {
            assertTrue(name, Regex("\"name\"\\s*:\\s*\"$name\"").containsMatchIn(pack))
            assertTrue(name, name.none { it == '\u8354' || it == '\u7832' })
        }
        // MTR's own characters: 茘 (U+8318) and 炮 (U+70AE).
        for (name in listOf("\u8318景", "\u8318枝角", "\u70AE台山")) assertTrue(name, "\"$name\"" in pack)
    }

    @Test fun swift644Sweep() {
        val names = listOf(
            "左營", "南港", "台中", "潮州", "高雄", "新左營", "尼崎", "京都", "小倉", "新神戶", "新大阪",
            "延岡", "長崎", "武雄溫泉", "鹿兒島中央", "熊本", "新鳥栖", "筑後船小屋", "新水俁", "博多", "大阪難波", "姪濱",
        )
        val output = StringBuilder()
        fun row(vararg values: Any) {
            output.append(values.joinToString(" ")).append('\n')
        }
        for (rail in Engine.urbanLines + Engine.overseasLines) for (short in listOf(false, true)) {
            val line = rail.line(emptyList(), if (short) rail.shares else null, endsAt = if (short) "熊本" else null)
            with(line) {
                row(
                    id, runsID, cars, platformLength(true), platformLength(false), keepsRight, isDoubleTrack,
                    turnsBackBetween, paysForFirstStop, keepsEndsShort(short), leavesAt ?: "-", leavesToTheRight,
                    rulingGrade.toBits(), stationLayout.ends(line).endLevels, overtakeStations.joinToString("/"),
                )
                for (name in names) {
                    val loops = Engine.realLoops(system, network, name, short)
                    val layout = stationLayout.ends(line, name)
                    row(
                        name, platformLength(true, name), layout.endLevels, layout.reach(3).toInt(), layout.ramp(2).toInt(),
                        endsAtItsPlatforms(name), Engine.realTracks(runsID)[name] ?: 0,
                        loops?.joinToString(",") { "${it.offset.toBits().toULong()}/${it.level}/${it.second}" } ?: "-",
                    )
                }
            }
        }
        for (n in 0..512) {
            val d = n * 64.0
            val at = Engine.alignedStations(
                listOf(Engine.Station(5000.0, 0.0), Engine.Station(20000.0, 1.0), Engine.Station(35000.0, 2.0)),
                listOf(d to d + 800, 15000.0 to 18000.0, 24000 + d to 25000 + d), 3000.0, 40000.0, 8000.0, 10000.0,
            )
            val lengths = Engine.clampedPlatformLengths(
                at.map { it.along }, 40000.0, listOf(1024L, 2048L, 4096L), listOf(16384L, 20480L, 8192L),
                listOf(0, n % 3, 0), listOf(0, 0, n % 2), n % 3 == 0, listOf(d / 8),
            ) { _, half -> Engine.Layout.metro.holding(half) }
            row(at.joinToString(",") { it.along.toInt().toString() }, lengths.joinToString(","))
        }
        // Decision 2386: Nankai's Airport Line leaves the Main Line at Izumisano, where its trains turn back; with
        // that put back, every row is as it was.
        val before = output.toString().replace(Regex("(?m)^(nankai:NKA .* )(?:-|泉佐野) true( \\d+ .*)$"), "$1- false$2")
            .replace(Regex("(?m)^(nankai:NK .* false true )true( true false - .*)$"), "$1false$2")
        assertEquals(4, output.lines().zip(before.lines()).count { (now, then) -> now != then })
        assertEquals("22991e455f2fbf13c9cba6dbfd15496b3eed8d0065f399b5a5ad67789b8dda8c", sha(before.toByteArray()))
    }

    /**
     * Decision 2224: the main track, one loop 5 m west and four 11, 17, 23 and 29 m east. The Nippo
     * Line runs south, so its right is west; world y grows southward.
     */
    /** Decision 2290: Miaoli's loops as far out as the real ones, as Swift's `HighSpeedStationTracks.miaoli`. */
    @Test
    fun `Miaoli's two loops stand where the real ones do`() {
        val loops = requireNotNull(Engine.realLoops("thsr_sched", "THSR", "苗栗", false))
        assertEquals(listOf(6.5, -6.5), loops.map { it.offset / Engine.METRE })
        assertEquals(listOf(1, 1), loops.map { it.level })
        assertEquals(listOf(false, true), loops.map { it.second })
        assertNull(Engine.realLoops("thsr_sched", "THSR", "雲林", false))
    }

    /** Decision 2377: Changhua's, whose two main tracks are not midway between its platforms. */
    @Test
    fun `Changhua's two loops stand where the real ones do`() {
        val loops = requireNotNull(Engine.realLoops("thsr_sched", "THSR", "彰化", false))
        assertEquals(listOf(8.0, -5.0), loops.map { it.offset / Engine.METRE })
        assertEquals(listOf(1, 1), loops.map { it.level })
        assertEquals(listOf(false, true), loops.map { it.second })
    }

    @Test fun nobeokaStandsItsLoopsAsTheRealStation() {
        val loops = requireNotNull(Engine.realLoops("jrkyushu", "NS", "延岡", true))
        assertEquals(listOf(-11.0, 5.0, -17.0, -23.0, -29.0), loops.map { it.offset / Engine.METRE })
        assertEquals(listOf(1, 1, 2, 3, 4), loops.map { it.level })
        assertTrue(loops.none { it.second })
        assertEquals(5, loops.size)
        assertNull(Engine.realLoops("jrkyushu", "NS", "延岡", false))

        val names = listOf("市棚", "延岡", "南延岡")
        val line = Engine.overseasLines.first { it.system == "jrkyushu" && it.network == "NS" }.line(names)
        val x = 200000.0
        val stations = names.mapIndexed { i, name ->
            Stations.Data(CatalogWorldVector(x, 100000.0 + i * 300000), if (name == "延岡") 6 else 2)
        }
        val layout = Stations.LayoutInput(line, stations, true, true, false)
        val path = Geometry.Path(listOf(CatalogWorldVector(x, 0.0), CatalogWorldVector(x, 800000.0)))
        val positions = requireNotNull(layout.positions(path, true))
        val junctions = requireNotNull(Laying.junctions(layout, positions, emptySet(), Laying.Connections()))
        val tracks = requireNotNull(Laying.tracks(
            layout, path, positions, junctions, false, emptyList(), 0.025, Geometry.LevelRise(0),
        ) { null })
        val stands = tracks.platforms.filter { it.stop == 1 }.map { platform ->
            val piece = tracks.pieces[platform.at.piece]
            val i = piece.distances.indexOfLast { it <= platform.at.distance }.coerceIn(0, piece.nodes.lastIndex - 1)
            // The platform's stretch lies straight beside the main track: both its ends stand as far off.
            assertEquals(piece.nodes[i].x, piece.nodes[i + 1].x)
            (x - piece.nodes[i].x) / Engine.METRE
        }
        assertEquals(listOf(-29.0, -23.0, -17.0, -11.0, 0.0, 5.0), stands.sorted())
    }

    @Test fun connectedTilesOnly() {
        fun buy(tiles: Set<Int>) = Engine.buyingOrder(tiles, listOf(3)) { listOf(it - 1, it + 1) }
        assertEquals(listOf(2, 1, 4), buy(setOf(4, 1, 2, 3)))
        assertNull(buy(setOf(2, 5)))
    }

    @Test fun retriesKeepMostSharedStopsAndRestoreInnerOptions() {
        val followed = setOf(2, 4, 6, 8)
        val outcome = Offers.offerFollowing { kept ->
            Offers.Attempt(kept, kept != null && 4 !in kept && 6 !in kept, followed = followed)
        }
        assertEquals(setOf(2, 8), outcome.value)
        val line = Engine.RealBranchLine("S", "", "", emptyList(), "jrwest", after = "jrwest:R")
        val attempts = mutableListOf<Offers.Options>()
        val found = Offers.laidOffer(line, Offers.Inputs(hasTracedDepot = true, hasSecondLead = true, sharesIslands = true)) { o, _ ->
            attempts.add(o)
            Offers.Attempt(o, !o.secondLeads && o.joining && o.clearing && o.shared, crossesTrack = true)
        }
        assertTrue(found.acquired)
        assertTrue(found.value.islands)
        assertEquals(19, attempts.size)
        assertTrue(attempts.first().joining)
        assertTrue(attempts[4].besideThrough)
    }

    /** Decision 2305: refused on its host's track, it is laid beside it at the islands they share before those are given up. */
    @Test fun aLineOnItsHostsTrackKeepsTheirIslandsBesideIt() {
        val line = Engine.RealBranchLine("NKA", "", "", emptyList(), "nankai")
        for (shared in listOf(true, false)) {
            val found = Offers.laidOffer(line, Offers.Inputs(hasHost = true, sharesIslands = true, laysSharedTrack = shared), Offers.Options(corridors = true)) { o, _ ->
                Offers.Attempt(o, !o.corridors || !o.islands)
            }
            assertTrue(found.acquired)
            assertEquals(shared, found.value.islands)
            assertEquals(!shared, found.value.corridors)
        }
    }

    /** Decision 2305: a spread's slope is how fast it goes out, and an island's of before has none. */
    @Test fun aSpreadGoesOutAtItsSlope() {
        val spread = Laying.Island(1_000.0, 17_640.0, 60_000.0, 88_800.0, out = 1_408.0, isSpread = true)
        for (place in listOf(1_500.0, 9_320.0, 17_000.0, 30_000.0, 61_000.0, 80_000.0)) {
            val rise = (Laying.islandOut(listOf(spread), place + 1) - Laying.islandOut(listOf(spread), place - 1)) / 2
            assertEquals(rise, Laying.spreadSlope(listOf(spread), place), 1e-6)
        }
        assertEquals(1_408.0, Laying.islandOut(listOf(spread), 30_000.0), 0.0)
        assertEquals(0.0, Laying.islandOut(listOf(spread), 88_800.0), 0.0)
        assertEquals(0.0, Laying.spreadSlope(listOf(spread.copy(isSpread = false)), 9_320.0), 0.0)
    }

    @Test fun bundlesCanBeConnectedByAFormerPurchase() {
        val sale = Offers.workOutRealLineSale(
            emptyMap(), mapOf(
                "hkmtr:TCL" to Offers.Runs(listOf("A", "B")), "hkmtr:AEL" to Offers.Runs(listOf("B", "C")),
                "hkmtr:TML" to Offers.Runs(listOf("C", "D")), "hkmtr:DRL" to Offers.Runs(listOf("A", "X")),
                "kyushushinkansen:KS" to Offers.Runs(listOf("博多", "熊本", "X")),
                "kyushushinkansen:KS to 熊本" to Offers.Runs(listOf("博多", "熊本")),
            ), setOf("hkmtr:AEL"), true, { _, name -> name != "X" },
        )
        assertEquals(listOf("hkmtr:TCL", "hkmtr:TML"), sale.bundles.first().map { it.id })
        assertEquals("kyushushinkansen:KS to 熊本", sale.lines.last().runsID)
        assertEquals("hkmtr:DRL", sale.partlyOnTheMap.single().id)
        assertTrue(sale.bought)
    }

    @Test fun elevatedAndUndergroundSharing() {
        val line = Engine.RealBranchLine("PINGXI", "", "", listOf("a", "b", "c"))
        val heights = Stations.heights(
            line, listOf(0.0, 20000.0, 40000.0),
            listOf(
                Stations.HeightData(0.0, true, -832.0),
                Stations.HeightData(0.0, true, null, 768.0),
                Stations.HeightData(0.0, true, -832.0),
            ), listOf(Engine.Carried(0.0, 11000.0, true), Engine.Carried(29000.0, 40000.0, false)), false, null, true,
        )
        assertEquals(Stations.Height(-832.0, -832.0, true, false), heights[0])
        assertEquals(Stations.Height(768.0, 768.0, false, true), heights[1])
        assertEquals(Stations.Height(640.0, 1664.0, false, false), heights[2])
    }

    @Test fun quadWalkAvoidsAShorterDetourAndHonoursAllowedEdges() {
        fun node(n: Long) = TrackTraversal(TrackEdgeID(n), TrackEdgeDirection.FORWARD)
        val net = object : Routes.Network {
            override fun length(edge: TrackEdgeID) = if (edge.number == 3L) 10000L else 100L
            override fun transitions(after: TrackTraversal) = when (after.edge.number) {
                1L -> listOf(node(2), node(3))
                2L, 3L -> listOf(node(4))
                else -> emptyList()
            }
        }
        val local = Routes.Track(LineRunsEngine.RunLane.LOCAL, true)
        val tracks = (1L..4L).associate { TrackEdgeID(it) to if (it == 2L) local.copy(lane = LineRunsEngine.RunLane.EXPRESS) else local }
        fun walk(allowed: Set<TrackEdgeID>) = Routes.quadWalk(node(1), TrackEdgeID(4), setOf(local), tracks, allowed, net)
        assertEquals(listOf(node(1), node(3), node(4)), walk(tracks.keys))
        assertEquals(listOf(node(1), node(2), node(4)), walk(tracks.keys - TrackEdgeID(3)))
        assertNull(walk(tracks.keys - TrackEdgeID(4)))
    }

    internal object FlatMap : Build.Environment {
        override fun buyTile(world: GameWorld, tile: ZoningTile) = error("No expansion")
        override fun readLand(world: GameWorld) = Unit
        override fun readGround(world: GameWorld, points: List<CatalogPlanPoint>) = GameErrorOutcome.Done(Unit)
        override fun edgeUnder(world: GameWorld, at: WorldCoordinate) = null
        override fun stateTrack(world: GameWorld, lay: () -> Unit) = error("Company track")
        override fun stationDemand(world: GameWorld, station: StationID, demand: StationDemand) = GameErrorOutcome.Done(Unit)
        override fun kyushuFares(world: GameWorld) = error("No surcharge")
        override fun throughRoutes(world: GameWorld, plan: Build.Acquisition, stations: List<StationID>, platforms: Map<Int, List<TrackPlatform>>) =
            error("No through service")
        override fun corridorPlatforms(world: GameWorld, plan: Build.Acquisition, stations: List<StationID>) = emptyList<TrackPlatform>()
        override fun updateCorridors(world: GameWorld, plan: Build.Acquisition, line: GameWorldEngine.LineID, before: GameWorld) =
            GameErrorOutcome.Done(Unit)
    }

    @Test fun purchaseAndLateRefusalLeaveInputWorldUntouched() {
        val world = GameWorld(CatalogWorldBounds(400000, 400000), GameEconomy(Money(100_000_000_000)))
        val before = world.deepCopy()
        val piece = Build.Piece(
            listOf(WorldCoordinate(50000, 50000), WorldCoordinate(100000, 50000), WorldCoordinate(150000, 50000)),
            List(2) { TrackClearanceCurve.Straight }, listOf(0.0, 50000.0, 100000.0), TrackProfileStructure.SURFACE, false, emptyList(),
        )
        val demand = StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 100)
        val plan = Build.Acquisition(
            "tra:PINGXI", listOf(piece),
            listOf(Build.Stop("A", CatalogPlanPoint(70000, 50000), null, demand), Build.Stop("B", CatalogPlanPoint(130000, 50000), null, demand)),
            listOf(Build.Platform(0, Build.PieceAt(0, 18000.0), 4096), Build.Platform(1, Build.PieceAt(0, 78000.0), 4096)),
            "Pingxi", null, listOf(LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(600, 600), LineRunsEngine.LineRunTime(900, 900)))),
            emptyList(), 3, null, 100,
        )
        val result = Build.build(plan, world, FlatMap)
        assertTrue(result.toString(), result is GameErrorOutcome.Done)
        val bought = (result as GameErrorOutcome.Done).value
        assertEquals(2, bought.world.network.edges.size)
        assertEquals(2, bought.world.network.platforms.size)
        assertEquals(300_000_000L, bought.price.riders.amount)
        assertEquals(world.economy.balance - bought.world.economy.balance, bought.price.total)
        assertEquals("tra:PINGXI", bought.world.acquisitions.single().realLine)
        assertEquals(GameErrorOutcome.Refused(GameError.InvalidAcquisition), Build.build(plan.copy(dailyRiders = -1), world, FlatMap))
        // Decision 2565: a long line of the Taiwan Railway turns block sections on in a simple game.
        assertEquals(false, bought.world.blockSections)
        val blocks = (Build.build(plan.copy(blockSections = true), world, FlatMap) as GameErrorOutcome.Done).value
        assertTrue(blocks.world.blockSections)
        assertEquals(bought.price, blocks.price)
        assertEquals(before, world)
    }

    /** Decision 2565: as `RealBranchLine.turnsBlockSectionsOn` and `RealBranchLine.sellsHighSpeedRail(_:)`. */
    @Test fun blockSectionsAloneDoNotSellTheHighSpeedRail() {
        val swift = generateSequence(File("").absoluteFile) { it.parentFile }
            .map { it.resolve("Sources/GamePresentation/RealLineAcquisition.swift") }.first { it.isFile }.readText()
        val names = swift.substringAfter("static let turnsBlockSectionsOn: Set<String> = [").substringBefore("]").split(",").map { it.trim() }.filter { it.isNotEmpty() }
        assertEquals(Engine.turnsBlockSectionsOn, names.map { swift.substringAfter("static let $it = \"").substringBefore("\"") }.toSet())
        val world = GameWorld(CatalogWorldBounds(200000, 100000), GameEconomy(Money(10_000_000_000)))
        assertEquals(false, Engine.sellsHighSpeedRail(world))
        world.blockSections = true
        assertEquals(false, Engine.sellsHighSpeedRail(world))
        world.realisticOperation = true
        assertTrue(Engine.sellsHighSpeedRail(world))
        world.blockSections = false
        assertEquals(false, Engine.sellsHighSpeedRail(world))
    }

    @Test fun flatBranchFromProjectionToPriceAndPurchase() {
        val world = GameWorld(CatalogWorldBounds(400000, 400000), GameEconomy(Money(100_000_000_000)))
        val line = Engine.RealBranchLine("PINGXI", "Pingxi", "平溪線", listOf("A", "B"))
        val points = listOf(CatalogWorldVector(70000.0, 50000.0), CatalogWorldVector(170000.0, 50000.0))
        val layout = Stations.LayoutInput(line, points.map { Stations.Data(it, 1) }, false, false, false)
        val path = Geometry.extended(
            Geometry.Path(points).smoothed(), layout.runOnLength(0, false), layout.runOnLength(1, false),
        )
        val run = LineRunsEngine.LineRun(0, 1, listOf(LineRunsEngine.LineRunTime(600, 600), LineRunsEngine.LineRunTime(900, 900)))
        val drawing = Planning.Drawing(
            layout, path, Planning.Timetable(
                listOf(Planning.Call(run, false, "", "")), mapOf("A" to 1), mapOf("A" to 400L, "B" to 100L),
            ),
            List(2) { Stations.HeightData(0.0) }, emptyList(), Laying.Connections(),
            points.mapIndexed { i, point -> Build.Stop(line.stops[i], point.plan, null, StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 100)) },
            "Pingxi", null, { "Pingxi Train $it" }, { Geometry.LevelRise(0) }, { false }, { 0.0 },
        )
        val offer = Planning.offer(world, line, FlatMap, Offers.Inputs()) { drawing }
        val plan = requireNotNull(offer.acquisition) { "${offer.problem} ${offer.error}" }
        val session = RealLineAcquisitionSession()
        val bundle = listOf(line)
        val offers = listOf(offer, offer.copy(trial = null))
        assertTrue(offer.trial != null)
        val pending = session.offerRealLine(bundle, 1, 1)
        session.memoryRunsShort(DeviceMemoryTier.LOW_RAM_4GB)
        session.prepared(pending, offers, 1, 1)
        val released = offers.map { it.copy(trial = null) }
        assertEquals(released, session.shown)
        val fresh = session.offerRealLine(bundle, 1, 1)
        session.memoryRunsShort(DeviceMemoryTier.STANDARD)
        session.prepared(fresh, offers, 1, 1)
        assertEquals(offers, session.shown)
        session.memoryRunsShort(DeviceMemoryTier.LOW_RAM_4GB)
        assertEquals(released, session.shown)
        val rebuilt = session.acquireRealLine(requireNotNull(session.shown).first(), world, FlatMap)
        assertEquals(offer.price, (rebuilt as GameErrorOutcome.Done).value.purchase.price)
        assertEquals(100L, plan.dailyRiders)
        assertEquals(100000L / 64, plan.metres)
        assertTrue(world.network.edges.isEmpty())
        val bought = Build.build(plan, world, FlatMap)
        assertTrue(bought.toString(), bought is GameErrorOutcome.Done)
        val result = (bought as GameErrorOutcome.Done).value
        assertEquals(offer.price, result.price)
        assertEquals(1, result.world.trains.size)
        assertEquals(plan.trains.single().name, result.world.trains.single().name)
    }

    @Test fun cardDiscardsStaleResultsAndRepricesWhenRailwaysChange() {
        val session = RealLineAcquisitionSession()
        val bundle = listOf(Engine.urbanLines.first().line(listOf("A", "B")))
        val stale = session.offerRealLine(bundle, 3, 7)
        val active = session.offerRealLine(bundle, 3, 7)
        assertNull(session.prepared(stale, emptyList(), 3, 7))
        assertNull(session.shown)
        val next = requireNotNull(session.prepared(active, emptyList(), 3, 8))
        assertEquals(8L, next.railways)
        session.closeRealLineOffer()
        assertNull(session.prepared(next, emptyList(), 3, 8))
        assertNull(session.shown)
    }

    @Test fun cutoffAndLocalizedReceipt() {
        assertTrue(Build.startsToday(GameTime(14399)))
        assertEquals(false, Build.startsToday(GameTime(14400)))
        assertEquals(false, Build.startsToday(GameTime(-1)))
        val acquired = RealLineAcquisitionText.Acquired(
            GameWorldEngine.LineID(1), "A", null, "B", "C", 3, 1250, 1, 7, true, false,
        )
        val text = RealLineAcquisitionText(AdvisorLanguage.TRADITIONAL_CHINESE)
        assertEquals("今天首班車起由你經營", text.handoverText(true))
        assertEquals("明天首班車起由你經營", text.handoverText(false))
        // Decision 603: the Xiaobitan Branch is laid as a single track, the Xinbeitou one as two.
        assertEquals(listOf(false, true), listOf("G_XBT", "R_XBT").map { network ->
            Engine.urbanLines.first { it.network == network }.line(listOf("A", "B")).isDoubleTrack
        })
        assertEquals("3 站、1.2 公里、1 列車", text.sizeText(acquired))
        assertEquals("真實班次：平日 14 班", text.timetableText(acquired.copy(with = listOf(acquired))))
        val japanese = RealLineAcquisitionText(AdvisorLanguage.JAPANESE)
        assertEquals("阪神なんば線", japanese.name(Engine.RealBranchLine("HSN", "", "", emptyList(), "hanshin")))
    }

    @Test fun stationOrderAndTwoDirectionsOnDoubleTrack() {
        val line = Engine.RealBranchLine("LIUJIA", "Liujia", "六家線", listOf("甲", "乙", "丙"))
        val stations = List(3) { Stations.Data(CatalogWorldVector(50000.0 + it * 120000, 30000.0), 2) }
        val layout = Stations.LayoutInput(line, stations, false, false, false)
        val path = Geometry.Path(listOf(CatalogWorldVector(0.0, 30000.0), CatalogWorldVector(340000.0, 30000.0)))
        assertNull(layout.copy(stations = stations.reversed()).positions(path, true))
        val positions = requireNotNull(layout.positions(path, true))
        val junctions = requireNotNull(Laying.junctions(layout, positions, emptySet(), Laying.Connections()))
        val tracks = requireNotNull(Laying.tracks(
            layout, path, positions, junctions, false, emptyList(), 0.025, Geometry.LevelRise(0),
        ) { null })
        assertEquals(4, tracks.pieces.size)
        assertEquals(listOf(0, 1), tracks.platforms.filter { it.stop == 1 }.map { it.at.piece })
        assertEquals(0, tracks.pieces[1].start?.piece)
        assertEquals(0, tracks.pieces[1].end?.piece)
        assertTrue(tracks.pieces[1].nodes.any { it.y == 29680L })
        val starts = Planning.starts(
            line, false, mapOf("乙" to 2), positions, tracks.platforms, emptyList(), emptyList(), Int::toString,
        )
        assertEquals(listOf(false, false), starts?.map { it.forward })
        assertNull(Planning.starts(
            line, false, mapOf("乙" to 3), positions, tracks.platforms, emptyList(), emptyList(), Int::toString,
        ))
    }

    /**
     * Decision 2386: where a depot's crossovers may stand in a station's throat, the rows of
     * `testACrossoverStandsInAThroatOnlyAcrossFromItsLoops` (iOS); and with the yard's turnout chosen among the stations.
     */
    @Test fun depotCrossoversInAStationsThroat() {
        val metre = Engine.METRE
        fun along(range: ClosedRange<Double>) = range.start * metre..range.endInclusive * metre
        fun loop(a: Int, b: Int, offset: Int, onSecond: Boolean) = Depot.ThroatLoop(a * metre, b * metre, offset * metre, onSecond)
        fun marks(
            span: ClosedRange<Double>, loops: List<Depot.ThroatLoop>, side: Double = -1.0, platforms: ClosedRange<Double> = 690.0..846.0,
        ) = Depot.marks(1_000 * metre, 100 * metre, side, listOf(Depot.Throat(along(span), along(platforms), loops)))
            ?.map { it / metre }
        val plain = listOf(870.0, 970.0, 1000.0, 1140.0, 1170.0, 1270.0)
        val moved = listOf(870.0, 968.0, 1000.0, 1140.0, 1170.0, 1270.0)
        val airport = listOf(loop(674, 918, 11, false), loop(674, 968, 18, false))
        assertEquals(plain, marks(674.0..862.0, emptyList()))
        assertNull(marks(674.0..968.0, emptyList()))
        assertNull(marks(674.0..968.0, listOf(loop(674, 918, 11, false), loop(674, 968, -11, true))))
        assertNull(marks(674.0..968.0, listOf(loop(674, 918, 11, false)), side = 1.0))
        assertEquals(moved, marks(674.0..968.0, airport))
        assertEquals(moved, marks(674.0..968.0, listOf(loop(674, 968, -11, true)), side = 1.0))
        assertEquals(
            listOf(870.0, 970.0, 1000.0, 1140.0, 1172.0, 1270.0),
            marks(1172.0..1600.0, listOf(loop(1172, 1600, 11, false)), platforms = 1300.0..1456.0),
        )
        assertNull(marks(674.0..972.0, listOf(loop(674, 972, 11, false))))
        assertNull(marks(674.0..968.0, listOf(loop(674, 968, 11, false)), platforms = 690.0..856.0))

        val yard = Laying.Site("Hineno Depot", 1_000 * metre, -1.0, 100 * metre, tracedWay = 1.0)
        val seconds = listOf(Laying.Second(0.0, 5_000 * metre, 100 * metre, 100 * metre, 0..1))
        for (loops in listOf(airport, emptyList())) {
            val forced = mutableListOf<Double>()
            val taken = mutableListOf<ClosedRange<Double>>()
            val throat = Depot.Throat(along(674.0..968.0), along(690.0..846.0), loops)
            val exits = Laying.turnouts(
                Laying.Sites(listOf(yard), 5_000 * metre, emptyList()), seconds, listOf(throat.span), 100 * metre, 156 * metre, taken, forced, listOf(throat),
            )
            assertEquals(if (loops.isEmpty()) emptyList() else listOf(Laying.Exit.DOUBLE), exits.map { it.exit })
            assertEquals(if (loops.isEmpty()) emptyList() else moved, forced.map { it / metre })
            assertEquals(forced, exits.flatMap { it.marks })
        }
    }

    @Test fun singleTrackYardClearsBothStationAndLead() {
        val yard = Laying.Site("A", 10000.0, -1.0, 6400.0, tracedWay = 1.0)
        val marks = mutableListOf<Double>()
        val taken = mutableListOf<ClosedRange<Double>>()
        val exits = Laying.turnouts(
            Laying.Sites(listOf(yard), 40000.0, listOf(13000.0..15000.0)), emptyList(),
            listOf(9500.0..12000.0), 6400.0, 2048.0, taken, marks,
        )
        assertEquals(Laying.Exit.SINGLE, exits.single().exit)
        assertEquals(listOf(16920.0), marks)
        assertEquals(15000.0..18840.0, taken.single())
    }

    @Test fun loadingDoesNotComputeTheSale() {
        val text = RealLineAcquisitionText(AdvisorLanguage.TRADITIONAL_CHINESE)
        assertEquals("真實鐵路還在載入。", text.realLinesForSaleNote(false, true, false) { error("loading") })
        assertNull(text.realLinesForSaleNote(true, true, true) { error("lesson") })
    }

    @Test fun swift644RoutesAndLanes() {
        val output = StringBuilder()
        for (n in 0 until 256) {
            val platforms = (0..4).associateWith { i ->
                List((n + 3 * i) % 7 + 1) { j ->
                    TrackPlatform(i + 1L, TrackEdgeID(i * 10 + j + 1L), 100, 5100)
                }
            }
            val runs = listOf(
                LineRunsEngine.LineRun(0, 3, emptyList(), passes = listOf(1, 2)),
                LineRunsEngine.LineRun(4, 1, emptyList(), passes = listOf(2)),
                LineRunsEngine.LineRun(1, 3, emptyList(), passes = listOf(2)),
            )
            var prefs = Routes.routePreferences(platforms, 5, n % 2 == 0, n % 4 < 2)
            prefs = prefs + Routes.passingLegs(runs, prefs)
            prefs = Routes.standingAlternates(runs, prefs, platforms, 5)
            if (n % 3 == 0) prefs = Routes.releasedFromOwnPlatforms(prefs, setOf(1, 3))
            for (p in prefs) {
                val edges = (listOf(p.platform) + p.alternates).joinToString(",") { it.edge.number.toString() }
                output.append("$n ${p.from} ${p.to} $edges\n")
            }
        }
        for (i in 0 until 64) {
            val offset = (i - 32) * 80.0
            val way = Geometry.Path(listOf(
                CatalogWorldVector(0.0, offset), CatalogWorldVector(12000.0, offset + 500), CatalogWorldVector(30000.0, offset),
            ))
            val other = Geometry.Path(listOf(CatalogWorldVector(0.0, 0.0), CatalogWorldVector(30000.0, 0.0)))
            val lane = Geometry.Lane(if (i % 2 == 0) "jrwest:A" else "jrwest:R", -30.0)
            val moved = Geometry.keptInLane(way, other, lane, -1920.0, listOf(Geometry.Island(15000.0, -704.0)), 2048.0)
            val aligned = Geometry.ontoPlatformTrack(moved, i % 3 == 0, CatalogWorldVector(0.0, 0.0), CatalogWorldVector(1000.0, 0.0), 512.0)
            for (path in listOf(moved, aligned)) {
                output.append(path.points.joinToString(" ") { "${it.plan.x},${it.plan.y}" }).append('\n')
            }
        }
        assertEquals("932810fabcb0c63a30465041d1319f3b935ea38d5161424208d64b990d19e1e1", sha(output.toString().toByteArray()))
    }

    @Test fun terminalCrossoversFaceTheCorrectTrackAtBothEnds() {
        val line = Engine.RealBranchLine("PINGXI", "Pingxi", "平溪線", listOf("甲", "乙"))
        val stations = List(2) { Stations.Data(CatalogWorldVector(50000.0 + it * 200000, 30000.0), 1) }
        val layout = Stations.LayoutInput(line, stations, false, false, false)
        val path = Geometry.Path(listOf(CatalogWorldVector(0.0, 30000.0), CatalogWorldVector(300000.0, 30000.0)))
        for (stop in 0..1) {
            val positions = requireNotNull(layout.positions(path, true)).toMutableList()
            val join = if (stop == 0) 90000.0 else 210000.0
            positions[stop] = positions[stop].copy(throatJoin = join to 6400.0)
            val junctions = requireNotNull(Laying.junctions(layout, positions, emptySet(), Laying.Connections()))
            val tracks = requireNotNull(Laying.tracks(
                layout, path, positions, junctions, false, emptyList(), 0.025, Geometry.LevelRise(0),
            ) { null })
            val crossing = tracks.pieces.last()
            assertEquals(stop, crossing.start?.piece)
            assertEquals(1 - stop, crossing.end?.piece)
            assertEquals(2, tracks.platforms.count { it.stop == stop })
        }
    }
}

package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.RealLineAcquisitionBuild as Build
import io.github.a91453.railwaygame.RealLineAcquisitionEngine as Engine
import io.github.a91453.railwaygame.RealLineAcquisitionGeometry as Geometry
import io.github.a91453.railwaygame.RealLineAcquisitionLaying as Laying
import io.github.a91453.railwaygame.RealLineAcquisitionOffers as Offers
import io.github.a91453.railwaygame.RealLineAcquisitionStations as Stations
import io.github.a91453.railwaygame.RealLineDepotEngine as Depot
import io.github.a91453.railwaygame.RealLineDepotTraceEngine as Trace
import io.github.a91453.railwaygame.RealLineJoiningEngine as Joining
import io.github.a91453.railwaygame.HighSpeedDemoEngine as Demo
import io.github.a91453.railwaygame.RealWorldDemoGroundEngine as Ground
import kotlin.math.abs

internal object RealLineAcquisitionPlanning {
    data class Call(val run: LineRunsEngine.LineRun, val positioning: Boolean, val train: String, val kind: String)
    data class Yard(
        val depot: Build.Depot, val stop: Int?, val along: Double, val stablesFor: String? = null,
    )
    data class Timetable(
        val calls: List<Call>, val overnight: Map<String, Int>, val riders: Map<String, Long>,
        val signals: Set<String> = emptySet(), val joined: List<Call>? = null, val stagesAtNamba: Boolean = false,
        /** Decision 2549: [RealLineRuns.expressOvernight]. */
        val expressOvernight: Map<String, List<Int>> = emptyMap(),
    ) {
        /** Decision 2549: its runs but those of the fast lane, for a line laid without that lane's tracks. */
        fun withoutExpresses() = copy(calls = calls.filter { it.run.lane != LineRunsEngine.RunLane.EXPRESS }, expressOvernight = emptyMap(),
            joined = joined?.filter { it.run.lane != LineRunsEngine.RunLane.EXPRESS })

        fun dailyRiders(line: Engine.RealBranchLine): Long = minOf(
            LineAcquisitionEngine.MAXIMUM_DAILY_RIDERS,
            line.stops.drop(if (line.paysForFirstStop) 0 else 1).filterNot { it in signals }.sumOf { riders[it] ?: 0L },
        )
        fun lineRuns(line: Engine.RealBranchLine, yards: List<Yard>) = (joined ?: calls).filter {
            when {
                !it.positioning && it.train != "回送" -> true
                joined != null -> !stagesAtNamba
                yards.isEmpty() || yards.any { yard -> yard.stop != null } -> true
                line.id == "tra:屏東線" && it.kind == "調度回送" -> true
                else -> line.keepsRunsAwayFromItsEnds && (it.run.from == 0 || it.run.from == line.stops.lastIndex)
            }
        }.map { it.run }
        fun turning(line: Engine.RealBranchLine) = calls.filter {
            !it.positioning && (line.id != "trtc:Y" || it.run.to == 0)
        }.flatMap { listOfNotNull(line.stops.getOrNull(it.run.from), line.stops.getOrNull(it.run.to)) }.toSet()
    }

    private fun berths(depot: Build.Depot, length: Long): ArrayDeque<Build.Start> {
        val lengths = depot.lengths ?: return ArrayDeque(depot.platforms.map { Build.Start("", it, true) })
        val slots = lengths.map { if (it < length) 0 else ((it - length) / (length + 2048L)).toInt() + 1 }
        val room = ArrayDeque<Build.Start>()
        for (slot in 0 until (slots.maxOrNull() ?: 0)) for ((i, at) in depot.platforms.withIndex()) {
            if (slot < slots[i]) room.addLast(Build.Start("", at, true, slot = slot))
        }
        return room
    }

    fun starts(
        line: Engine.RealBranchLine, real: Boolean, demand: Map<String, Int>, positions: List<Stations.Position>,
        platforms: List<Build.Platform>, yards: List<Yard>, elsewhere: List<Build.Start>, name: (Int) -> String,
        expresses: List<Build.Start> = emptyList(),
    ): List<Build.Start>? {
        val starts = elsewhere.toMutableList()
        val length = (line.cars - 1) * TrainLengthEngine.carPitch(line.trainType, real)
        val rooms = yards.map { berths(it.depot, length) }
        val reserved = yards.map { demand[it.stablesFor] ?: 0 }.toMutableList()
        for ((station, overnight) in demand.toSortedMap()) {
            val stop = line.stops.indexOf(station)
            if (line.isRing) {
                val nearest = yards.indices.sortedBy { i ->
                    if (stop < 0) 0.0 else {
                        val distance = abs(yards[i].along - positions[stop].at)
                        minOf(distance, positions[stop].pathLength + 80 * Engine.METRE - distance)
                    }
                }
                repeat(overnight) {
                    val yard = nearest.firstOrNull { rooms[it].isNotEmpty() } ?: return null
                    starts += rooms[yard].removeFirst()
                }
                continue
            }
            if (stop < 0) continue
            var count = overnight
            val last = line.stops.lastIndex
            val atEnd = yards.indices.filter { yards[it].stop == stop }
            val distance = compareBy<Int> { abs(yards[it].along - positions[stop].at) }
            val order = when {
                stop in 1 until last -> yards.indices.filter { yards[it].stop == null }.sortedWith(distance)
                atEnd.isNotEmpty() -> atEnd
                else -> yards.indices.filter { yards[it].stablesFor == station }.sortedWith(distance)
            }
            for (index in order) {
                if (yards[index].stablesFor == station) reserved[index] = 0
                while (count > 0 && rooms[index].size > reserved[index]) {
                    starts.add(rooms[index].removeFirst())
                    count--
                }
            }
            if (count == 0) continue
            var tracks = platforms.filter { it.stop == stop }
            var forward = stop < last
            if (positions[stop].second) {
                // Decision 2416: Haruka's set at Osaka starts the day toward the airport.
                forward = 2 * stop > last || line.id == "jrwest:HRK" && station == "大阪"
                if (forward != line.keepsRight) tracks = tracks.filter { it.at.piece != 0 } + tracks.filter { it.at.piece == 0 }
            }
            if (count > tracks.size) return null
            for (platform in tracks.take(count)) starts.add(Build.Start("", platform.at, forward))
        }
        starts += expresses
        val tandem = starts.indices.filter { starts[it].slot != null }
        val sorted = tandem.map { starts[it] }.sortedByDescending { it.slot }
        for ((index, start) in tandem.zip(sorted)) starts[index] = start
        return starts.mapIndexed { i, start -> start.copy(name = name(i + 1)) }
    }

    data class SurveyedDepot(val site: Depot.Site, val points: List<Depot.V>, val real: List<Depot.V>) {
        fun runOn(frame: CatalogWorldFrame, start: CatalogWorldVector, direction: CatalogWorldVector, least: Double): List<CatalogWorldVector>? {
            fun project(point: Depot.Geo) = frame.worldPosition(point.latitude, point.longitude).depotPoint()
            val end = start.depotPoint()
            val way = direction.depotPoint()
            site.traced?.let { trace -> return Trace.runOn(trace, real, end, way, least)?.map { it.vector() } }
            val yard = (points[2] - points[1]).unit
            val junction = end + way * maxOf(0.0, (points[0] - end).dot(way))
            site.fan?.let { fan ->
                val leads = fan.leads.map(::project)
                val throat = project(fan.throat)
                return if (fan.platform == null) Depot.FanLayout.lead(junction, way, leads, throat, yard).map { it.vector() }
                else Depot.FanLayout.lead(end, way, listOf(project(fan.platform), points[0]) + leads, throat, yard).drop(1).map { it.vector() }
            }
            val into = points[1] - yard * (50 * Engine.METRE)
            val handle = 0.4 * (into - junction).length
            return listOf(junction.vector()) + (1..16).map {
                Depot.bezier(junction, junction + way * handle, into - yard * handle, into, it / 16.0).vector()
            }
        }

        fun turnout(path: Depot.Path, ring: Boolean): Laying.Site? {
            if (site.beyond != null) return null
            val root = site.traced?.berths?.firstOrNull()?.nodes?.firstOrNull()?.let { real.getOrNull(it) } ?: points.first()
            val j = path.nearest(root).along
            val bearing = if (site.traced == null) null else {
                val indices = site.traced.berths.firstOrNull()?.nodes ?: return null
                Trace.bearing(indices.map { real.getOrNull(it) ?: return null }, path) ?: return null
            }
            val side = bearing?.side ?: (points[1] - path.point(j)).dot(path.tangent(j).normal)
            val ramp = site.crossoverRamp ?: (if (ring) 40 else 100) * Engine.METRE
            return Laying.Site(site.english, j, side, ramp, bearing?.way, site.throatTurnout,
                if (ring) site.strip == null else site.mayLeaveTheFirstTrack, farCrossoverFurther = site.farCrossoverFurther * Engine.METRE)
        }
    }

    private fun CatalogWorldVector.depotPoint() = Depot.V(x, y)
    private fun Depot.V.vector() = CatalogWorldVector(x, y)
    private fun Depot.NodeAt.reference() = Build.NodeAt(piece, node)
    private fun Depot.Piece.buildPiece() = Build.Piece(
        nodes.map { WorldCoordinate(it.plan.x.toLong(), it.plan.y.toLong(), it.z) },
        curves.map { if (it == null) TrackClearanceCurve.Straight else TrackClearanceCurve.Cubic(it.c1.vector().plan, it.c2.vector().plan) },
        distances, TrackProfileStructure.entries.first { it.rawValue == structure }, together, ground.map { it.vector().plan },
        start?.reference(), end?.reference(),
    )

    private fun secondLeads(d: Drawing, positions: List<Stations.Position>, junctions: Laying.Junctions): Laying.Junctions {
        val path = Depot.Path(d.path.points.map { it.depotPoint() })
        val spans = positions.map { it.station.start..it.station.endInclusive }
        val busy = (spans + positions.flatMap { p -> p.loops.map { it.range } } +
            junctions.turnouts.map { it.marks.first()..it.marks.last() } +
            junctions.crossovers.map { it.low..it.high } + junctions.islands.map { it.a..it.b }).toMutableList()
        val forced = junctions.forced.toMutableList()
        val updated = junctions.turnouts.map { t ->
            val depot = d.surveyed.firstOrNull { it.site.english == t.site.name } ?: return@map t
            val trace = depot.site.traced?.takeIf { it.secondLead != null } ?: return@map t
            val second = Trace.secondTurnout(trace, depot.real, path, t.at to t.first, t.site.ramp, spans,
                isDouble = { r -> junctions.seconds.any { r.start > it.a + it.out && r.endInclusive < it.b - it.back } },
                isClear = { r -> r.start > 0 && r.endInclusive < path.length &&
                    busy.none { it.start <= r.endInclusive && r.start <= it.endInclusive } }) ?: return@map t
            forced += second.marks
            busy += second.reach
            t.copy(second = second)
        }
        return junctions.copy(turnouts = updated, forced = forced)
    }

    private fun layDepots(
        d: Drawing, turnouts: List<Laying.Turnout>, pieces: MutableList<Build.Piece>, rise: Geometry.Rise,
    ): List<Yard>? {
        val line = d.layout.line
        val length = line.platformLength(d.layout.real)
        val path = Depot.Path(d.path.points.map { it.depotPoint() })
        val survey = Depot.Survey({ d.ground(it.vector()) }, d.text, water = { d.wet(it.vector()) })
        val yards = mutableListOf<Yard>()
        for (data in d.surveyed) {
            val site = data.site
            val stop = site.beyond?.let { line.stops.indexOf(it) }
            val turnout = turnouts.firstOrNull { it.site.name == site.english }
            if (stop == null && turnout == null) continue
            if (stop != null && stop != 0 && stop != line.stops.lastIndex) continue
            val j = turnout?.at ?: if (stop == 0) 0.0 else d.path.length
            fun Build.Piece.index(at: Double) = distances.indexOfFirst { abs(it - at) < 1 }
            val second = if (turnout != null && turnout.exit != Laying.Exit.SINGLE) (1 until pieces.size).firstOrNull {
                pieces[it].index(j) >= 0 && pieces[it].index(turnout.marks.first()) >= 0
            } ?: return null else 0
            val onFirst = turnout?.first != false || second == 0
            val piece = if (onFirst) 0 else second
            val track = pieces[piece]
            val nodes = track.nodes.mapIndexed { i, n ->
                Depot.LineNode(Depot.NodeAt(piece, i), Depot.V(n.x.toDouble(), n.y.toDouble()), n.z, path.tangent(track.distances[i]))
            }
            val node = nodes.getOrNull(track.index(j)) ?: return null
            val from = if (stop == 0) node.copy(way = -node.way) else node
            val trace = site.traced
            val secondary = turnout?.second?.track { at, first ->
                val id = if (first) 0 else (1 until pieces.size).firstOrNull { pieces[it].index(at) >= 0 } ?: return@track null
                val index = pieces[id].index(at)
                val n = pieces[id].nodes.getOrNull(index) ?: return@track null
                Depot.LineNode(Depot.NodeAt(id, index), Depot.V(n.x.toDouble(), n.y.toDouble()), n.z, path.tangent(at))
            }
            val laid = when {
                trace != null -> Trace.lay(site, trace, data.real, path, j, from, { rise.node(it).toDouble() }, pieces.size,
                    length, survey, grade = line.depotLeadGrade, beyond = stop != null, tandem = site.tandem, second = secondary)
                stop != null -> Depot.lay(site, from, pieces.size, length, survey, data.points.last())
                turnout != null -> {
                    val marks = turnout.marks.map { pieces[0].index(it) to pieces[second].index(it) }
                    if (marks.any { it.first < 0 || it.second < 0 }) return null
                    if (site.strip != null) Depot.strip(site, path, j, nodes, marks.map { it.second }, pieces.size, length, survey, second) else
                    Depot.lay(site, data.points, path, j, nodes, marks, pieces.size, length, survey, onFirst, second,
                        lineGrade = line.depotLeadGrade)
                }
                else -> null
            } ?: return null
            pieces += laid.pieces.map { it.buildPiece() }
            val depot = laid.depot
            yards += Yard(Build.Depot(depot.name, depot.at.vector().plan, depot.platforms.map {
                Build.PieceAt(it.piece, it.distance)
            }, depot.length, depot.lengths), stop, j, site.stablesFor)
        }
        return yards
    }

    data class ProfileRequest(
        val path: Geometry.Path, val positions: List<Stations.Position>, val heights: List<Stations.Height>,
        val grade: Double, val crossings: List<Geometry.Level>, val gentler: List<Geometry.GradeLimit>, val startHeight: Long? = null,
        val tied: Double? = null, val held: List<ClosedRange<Double>> = emptyList(),
        /** Decision 2386: [Laying.Details.parting]. */
        val parting: Pair<Double, Long>? = null,
    )

    /** Projected data from real railway traces, terrain and timetable resources. */
    data class Drawing(
        val layout: Stations.LayoutInput, val path: Geometry.Path, val timetable: Timetable,
        val heights: List<Stations.HeightData>, val carried: List<Engine.Carried>, val connections: Laying.Connections,
        val stops: List<Build.Stop>, val name: String, val color: GameWorldEngine.LineColor?,
        val trainName: (Int) -> String, val rise: (ProfileRequest) -> Geometry.Rise?,
        val wet: (CatalogWorldVector) -> Boolean, val ground: (CatalogWorldVector) -> Double,
        val yards: List<Yard> = emptyList(), val depotPaths: List<Geometry.Path> = emptyList(),
        val details: Laying.Details = Laying.Details(), val extraMarks: List<Double> = emptyList(), val depotPieces: List<Build.Piece> = emptyList(),
        val joins: Build.Joining? = null, val through: Build.ThroughService? = null,
        val elsewhere: List<Build.Start> = emptyList(), val before: List<Build.Stop> = emptyList(),
        val surveyed: List<SurveyedDepot> = emptyList(), val text: (String, String) -> String = { en, _ -> en },
        val sharesLane: Boolean = false, val ring: Geometry.Ring? = null, val zigzag: Geometry.Zigzag? = null,
        val seamRise: ((Geometry.Path, Long, Long) -> Geometry.Rise?)? = null,
    )

    data class GeographicStop(
        val point: Depot.Geo, val tracks: Int, val display: String, val ends: Pair<Depot.Geo, Depot.Geo>? = null,
        val tier: Int? = null, val measured: Double? = null, val throat: Stations.Throat? = null,
    )

    data class Geography(
        val stations: Map<String, GeographicStop>, val shape: List<Depot.Geo>, val timetable: Timetable,
        val name: String, val trainName: (Int) -> String, val demand: (CatalogPlanPoint) -> StationDemand,
        val ground: (CatalogWorldVector) -> Double, val wet: (CatalogWorldVector) -> Boolean,
        val rise: ((ProfileRequest) -> Geometry.Rise?)? = null, val traces: Geometry.Traces? = null,
        val color: GameWorldEngine.LineColor? = null, val islands: Set<String> = emptySet(),
        val hostStops: List<String> = emptyList(), val fullStops: List<String> = emptyList(),
        val mountainShapes: Map<String, List<Depot.Geo>> = emptyMap(),
        val depots: List<Depot.Site> = emptyList(), val depotCatalog: Depot.Catalog? = null,
        val text: (String, String) -> String = { en, _ -> en },
        val carried: (Geometry.Path) -> List<Engine.Carried> = { emptyList() },
        val seamRise: ((Geometry.Path, Long, Long) -> Geometry.Rise?)? = null,
        /** The same line laid from another's track, with the whole line's timetable (decisions 1067 and 1255). */
        val whenJoining: Geography? = null,
        /** A station's name as the game shows it, by its Chinese one. */
        val shown: (String) -> String = { it },
        /** Where a station of [fullStops] really is, by its Chinese name; `null` where the caller does not know. */
        val place: (String) -> Depot.Geo? = { null },
    )

    private class TerrainRise(private val value: Ground.TrackRise) : Geometry.Rise {
        override fun node(at: Double) = value.node(at)
        override fun height(at: Double) = value.height(at)
        override fun fits(a: Double, b: Double) = value.fits(a, b)
        override fun allowsNode(at: Double) = value.allowsNode(at)
        override fun allowsDeepNode(at: Double) = value.allowsDeepNode(at)
    }

    private fun Geography.profile(
        line: Engine.RealBranchLine, request: ProfileRequest, seamEnd: Long? = null, holds: (Geometry.Path) -> List<Ground.Level> = { emptyList() },
    ): Geometry.Rise? {
        val path = request.path
        val levels = request.positions.zip(request.heights).map { (p, h) ->
            Ground.Level(p.level.start..p.level.endInclusive, h.low, h.high, h.staysUnder)
        }.toMutableList()
        levels += holds(path)
        for (crossing in request.crossings) {
            val low = maxOf(0.0, crossing.along - 9 * Engine.METRE)
            val high = minOf(path.length, crossing.along + 9 * Engine.METRE)
            levels += Ground.Level(low..high, crossing.from, crossing.to)
        }
        request.parting?.let { (at, height) -> levels += Ground.Level(at..at + Laying.PARTING_LEVEL, height.toDouble(), height.toDouble()) }
        request.startHeight?.let { levels += Ground.Level(0.0..0.0, it.toDouble()) }
        seamEnd?.let { levels += Ground.Level(path.length..path.length, it.toDouble()) }
        request.tied?.let {
            levels += Ground.Level(0.0..0.0, it)
            levels += Ground.Level(path.length..path.length, it)
        }
        val samples = Ground.samples(path.length, levels)
        val points = samples.map(path::point)
        val mountain = line.id == "afr:AFR_ALISHAN"
        val ordinary = !mountain && !line.isRing
        val structures = if (mountain || seamEnd != null) emptyList() else carried(path).map {
            Ground.Carried(it.start..it.end, if (it.tunnel) Ground.Kind.tunnel else Ground.Kind.bridge)
        }
        val slack = when {
            mountain -> Ground.slack + 16 * Engine.METRE
            seamEnd != null -> Ground.slack
            else -> line.stationSlack
        }
        val ask = Ground.Asked(samples, points.map(ground), points.map(wet), levels, request.grade, structures, slack,
            sunk = ordinary, smooth = ordinary && line.trainType == RollingStockType.HIGH_SPEED, taut = ordinary,
            held = request.held.map { it.start..it.endInclusive },
            gentler = request.gentler.map { Ground.Gentler(it.range.start..it.range.endInclusive, it.share) })
        return Ground.trackRise(ask)?.let(::TerrainRise)
    }

    private fun Demo.WorldVector.vector() = CatalogWorldVector(x, y)
    private fun Geometry.Path.demo() = Demo.WorldPath(points.map { Demo.WorldVector(it) })

    private fun crossingPiece(
        piece: Build.Piece, from: Joining.Turnout, crossed: Set<TrackEdgeID>, world: GameWorld,
    ): Pair<Build.Piece, Int>? {
        val source = Joining.Piece(piece.nodes, null, piece.end?.let { Joining.NodeAt(it.piece, it.node) },
            piece.curves, piece.distances, piece.structure, piece.together, piece.ground)
        val (result, kept) = Joining.crossingFromAcross(source, from, crossed, world) ?: return null
        return piece.copy(nodes = result.nodes, curves = result.curves, distances = result.distances,
            ground = result.ground, startsOnTrack = result.startsOnTrack, crossings = result.crossings) to kept
    }

    private fun join(world: GameWorld, drawing: Drawing, geo: Geography, frame: CatalogWorldFrame, traced: Geometry.Path): Drawing? {
        val full = geo.fullStops
        val input = drawing.layout
        val line = input.line
        val host = line.after ?: return null
        val name = line.leavesAt ?: return null
        val stop = full.indexOf(name)
        if (stop < 0 || full.drop(stop) != line.stops || !line.isDoubleTrack) return null
        val theirs = world.acquisitions.firstOrNull { it.realLine == host }?.track?.toSet() ?: return null
        val point = Demo.WorldVector(input.stations.first().point)
        val next = Demo.WorldVector(input.stations[1].point)
        val end = if (stop == 0) Joining.continuingNode(point, next, world, theirs) else null
        val probe = Demo.WorldVector(traced.point(250 * Engine.METRE))
        val toward = if (line.id == "jrwest:S" && (probe - point).length > 10 * Engine.METRE) probe else next
        val leaving = if (end == null) Joining.leavingNode(point, toward, world) ?: return null else null
        val right = line.leavesToTheRight
        if (leaving != null && (Demo.WorldVector(leaving.node.plan) - Demo.WorldVector(leaving.across.node.plan))
                .dot(leaving.way.normal) * (if (right) -1 else 1) >= 0) return null
        val daimotsu = line.id == "hanshin:HSN"
        val tail = listOf(drawing.path.points.last())
        val split = if (right && !daimotsu && leaving != null) {
            val last = tail.map { Demo.WorldVector(it) }
            // Decision 2386: Kansai's airport lines where the drawings part.
            (if (line.partsFromItsDrawing) Joining.partingSplit(traced.demo(), leaving.node, leaving.across.node, theirs, last, world)
            else Joining.throughSplit(traced.demo(), leaving.node, leaving.across.node, theirs, last, world)) ?: return null
        } else null
        val at = end?.node ?: if (right) requireNotNull(leaving).node else requireNotNull(leaving).across.node
        val way = end?.way ?: if (right) requireNotNull(leaving).way else requireNotNull(leaving).across.way
        val inbound = if (leaving == null) end?.inbound else if (right) leaving.across.node else leaving.node
        val node = split?.first?.at ?: at
        val direction = (split?.first?.way ?: way).vector()
        val crossed = leaving?.onward?.takeUnless { right }
        val join = Geometry.Join(node, direction, stop, split?.let { Geometry.Path(it.path.points.map { p -> p.vector() }) })
        val path = Geometry.joinedPath(traced, join, tail, daimotsu) {
            crossed != null && Joining.flatCrossing(it.demo(), crossed, world) == null
        }
        val crossing = crossed?.let { Joining.flatCrossing(path.demo(), it, world) ?: return null }
        val across = split?.second ?: if (right && leaving != null) Joining.Turnout(leaving.across.node, leaving.across.way) else null
        val edges = split?.crossed ?: setOfNotNull(leaving?.onward)
        val details = Laying.Details(join = Geometry.Node(node.plan, direction, node.z),
            inbound = split?.second?.at ?: inbound, split = split != null, crossing = crossing?.let { it.along to it.at }, parting = split?.crossing,
            fromAcross = across?.let { start -> { piece -> crossingPiece(piece, start, edges, world) } })
        val station = end?.station ?: requireNotNull(leaving).station
        val before = full.take(stop).map { n ->
            // By either name, for the game may have been begun in another language, and the one that stands there.
            val named = world.stations.filter { !it.isDepot && (it.name == n || it.name == geo.shown(n)) }
            val real = geo.place(n)?.let { Demo.WorldVector(frame.worldPosition(it.latitude, it.longitude)) }
            val existing = (if (real == null) named.firstOrNull() else named.minByOrNull { (Demo.WorldVector(it.point) - real).length }
                ?.takeIf { (Demo.WorldVector(it.point) - real).length <= 450 * Engine.METRE }) ?: return null
            Build.Stop(n, existing.point, existing.id, drawing.stops.first().demand)
        }
        val data = input.stations.toMutableList()
        data[0] = data[0].copy(point = Demo.WorldVector((leaving?.across?.node ?: at).plan).vector())
        return drawing.copy(layout = input.copy(stations = data, joined = true, crossing = crossing?.along),
            path = path, details = details, before = before, joins = Build.Joining(host, stop, at, inbound),
            connections = drawing.connections.copy(fromEnd = end != null, leavesThrough = inbound != null),
            stops = listOf(drawing.stops.first().copy(existing = station)) + drawing.stops.drop(1),
            heights = listOf(drawing.heights.first().copy(joinedHeight = node.z.toDouble())) + drawing.heights.drop(1))
    }

    private fun joinedStarts(world: GameWorld, drawing: Drawing, yards: List<Yard>, stops: List<Build.Stop>): Drawing? {
        val join = drawing.joins ?: return drawing
        val line = drawing.layout.line
        val own = line.stops
        val full = drawing.before.map { it.name } + own
        val timetable = drawing.timetable
        val demand = timetable.overnight
        val stations = drawing.before + stops
        val taken = world.trains.mapNotNull { it.position?.traversal?.edge }.toSet()
        val length = line.platformLength(drawing.layout.real)
        val staged = drawing.elsewhere.toMutableList()
        val standing = mutableMapOf<String, Int>()
        fun available(p: TrackPlatform) = p.edge !in taken && p.end - p.start >= length
        fun stage(name: String, p: TrackPlatform, next: CatalogPlanPoint, here: CatalogPlanPoint? = null) {
            val location = world.network.geometry(p.edge)?.location((p.start + p.end) / 2) ?: return
            val way = Demo.WorldVector(next) - Demo.WorldVector(here ?: location.position.plan)
            val forward = location.direction.dx * way.x + location.direction.dy * way.y > 0
            staged += Build.Start("", Build.PieceAt(0, 0.0), forward, onPlatform = p)
            standing[name] = (standing[name] ?: 0) + 1
        }
        for ((name, count) in demand.toSortedMap()) {
            val index = full.indexOf(name)
            if (index !in 0 until join.stop) continue
            val id = stations[index].existing ?: continue
            val next = stations[index + 1].existing?.let { GameWorldEngine.station(world, it) } ?: continue
            val platforms = if (line.id == "hanshin:HSN") Joining.amagasakiTurnbacks(world, id) else world.network.platformsOf(id)
            val free = platforms.filter(::available).sortedWith(compareBy({ it.edge.number }, { it.start }))
            for (p in free.take(count)) stage(name, p, next.point, stations[index].at)
        }
        val first = own.first()
        val held = join.stop == 0 && yards.any { it.stablesFor == first }
        val namba = held && line.id == "kintetsu:A"
        val count = demand[first] ?: 0
        val host = world.acquisitions.firstOrNull { it.realLine == join.line }?.line
        if (join.stop == 0 && (!held || namba) && count > 0 && host != null) {
            val station = stops.first().existing ?: return null
            val free = Joining.platformsAtJoinedEnd(station, GameWorldEngine.LineID(host), world).filter(::available)
            if (free.size < (if (namba) 1 else count)) return null
            for (p in free.take(count)) stage(first, p, stops[1].at)
        }
        val tracks = own.zip(drawing.layout.stations.map { it.tracks }).toMap().toMutableMap()
        val trainLength = (line.cars - 1) * TrainLengthEngine.carPitch(line.trainType, drawing.layout.real)
        val capacity = yards.filter { it.stop == own.lastIndex }.sumOf { berths(it.depot, trainLength).size }
        if (capacity > 0) tracks[own.last()] = (tracks[own.last()] ?: 1) + capacity
        val overnight = if (held) demand.mapValues { (name, value) -> value - (standing[name] ?: 0) }
            else Joining.overnightOnOwnTrack(Joining.LineRuns(full, demand, tracks), own, tracks, standing.values.sum())
        return drawing.copy(elsewhere = staged, timetable = timetable.copy(overnight = overnight, stagesAtNamba = namba))
    }

    fun drawing(world: GameWorld, line: Engine.RealBranchLine, geo: Geography, options: Offers.Options): Drawing? {
        if (options.joining && geo.whenJoining != null) return drawing(world, line, geo.whenJoining, options)
        if (options.joining && line.id == "hanshin:HSN" && line.stops.firstOrNull() == "尼崎") {
            val namba = geo.stations["大阪難波"] ?: return null
            // The runs count the stations laid, one fewer before each; Amagasaki itself is then none of them.
            val calls = geo.timetable.calls.map { call ->
                val run = call.run
                call.copy(run = run.copy(from = run.from - 1, to = run.to - 1, passes = run.passes.map { it - 1 }.filter { it >= 0 }))
            }
            return drawing(world, line.copy(stops = line.stops.drop(1)),
                geo.copy(stations = geo.stations + ("大阪難波" to namba.copy(tracks = 8)), timetable = geo.timetable.copy(calls = calls)), options)
        }
        val anchor = world.geoAnchor ?: return null
        val frame = CatalogWorldFrame(CatalogGeoAnchor(anchor.latitude, anchor.longitude), world.geoAnchorBounds ?: world.bounds)
        fun project(p: Depot.Geo) = frame.worldPosition(p.latitude, p.longitude)
        if (line.stops.size < 2) return null
        val stations = line.stops.map { geo.stations[it] ?: return null }
        val sites = if (!options.depot) emptyList() else
            geo.depotCatalog?.let { if (options.realDepots) it.bought(line.runsID, false, world.blockSections) else it.sites(line.runsID) } ?: geo.depots
        val surveyed = sites.map { site ->
            SurveyedDepot(site, listOf(site.junction, site.yard.start, site.yard.end).map { project(it).depotPoint() },
                site.traced?.nodes.orEmpty().map { frame.worldPosition(it.latitude, it.longitude).depotPoint() })
        }
        val points = stations.mapIndexed { i, stop ->
            project(sites.firstOrNull { it.beyond == line.stops[i] }?.fan?.platform ?: stop.point)
        }
        val shape = geo.shape.map(::project)
        val ring = if (!line.isRing) null else Geometry.ring(shape, points,
            surveyed.filter { it.site.beyond == null }.map { it.points[0].vector() to it.points[1].vector() },
            line.platformLength(world.realCarLengths) / 2.0,
            line.stops.indexOf("大阪").takeIf { line.id == "jrwest:O" && it >= 0 }) ?: return null
        val order = ring?.order ?: stations.indices.toList()
        val service = line.copy(stops = order.map { line.stops[it] })
        val quad = QuadTrackSpec.declared(line.id)?.takeIf {
            options.expressPairs && !options.joining && it.laysExpressPair(line.stops) && !isHemmedIn(it, world) { Geometry.trace(line, points, geo.traces ?: return@isHemmedIn null) }
        }
        val islands = quad?.localIslands ?: line.islandStations(geo.islands)
        val real = Engine.realTracks(line.runsID)
        val data = order.map { i ->
            val s = stations[i]
            val throat = (s.throat ?: Stations.declared[line.id to line.stops[i]])?.takeIf {
                !line.isRing && ((i == 0 && !options.joining) || (i == stations.lastIndex && (!options.joining || it.straight)))
            }
            Stations.Data(points[i], maxOf(s.tracks, real[line.stops[i]] ?: 1), s.tier, s.measured,
                realEnds = s.ends?.let { project(it.first) to project(it.second) },
                island = options.islands && line.stops[i] in islands, throat = throat)
        }
        val runs = if (quad == null) geo.timetable.withoutExpresses() else geo.timetable
        val timetable = if (ring == null) runs else runs.copy(calls = runs.calls.map { call ->
            val run = call.run
            val way = if (!ring.turned) run.way else when (run.way) {
                EmptyRunPlatRingDirection.INNER -> EmptyRunPlatRingDirection.OUTER
                EmptyRunPlatRingDirection.OUTER -> EmptyRunPlatRingDirection.INNER
                null -> null
            }
            call.copy(run = run.copy(from = order.indexOf(run.from), to = order.indexOf(run.to), way = way,
                passes = run.passes.map { order.indexOf(it) }))
        })
        val input = Stations.LayoutInput(service, data, world.realCarLengths, world.blockSections,
            timetable.calls.any { it.run.passes.isNotEmpty() }, joined = options.joining, legs = Stations.trackLegs(service),
            noRoomAt = line.roomForAirportLine?.takeIf { (lines, _) -> world.acquisitions.any { it.realLine in lines } }?.second, quad = quad)
        val zigzag = if (line.id != "afr:AFR_ALISHAN") null else {
            if (data.any { it.tracks > 2 }) return null
            val turns = line.stops.indices.filter { it in 1 until line.stops.lastIndex &&
                line.stops[it] in setOf("第一分道", "第二分道", "神木") }.toSet()
            val half = line.platformLength(input.real) / 2.0
            val layout = Engine.Layout.lightRail.holding(half)
            val shapes = listOf("AFR_MAIN", "AFR_SHENMU").map { key -> geo.mountainShapes[key]?.map(::project) ?: return null }
            Geometry.zigzag(shapes, points, turns, data.map {
                if (it.tracks > 1) layout.reach(1) else half + 16 * Engine.METRE
            }) ?: return null
        }
        val traced = if (zigzag != null) zigzag.paths.first() else if (ring != null) ring.path else if (geo.traces != null)
            Geometry.trace(line, points, geo.traces) ?: return null
        else {
            if (shape.size < 2) return null
            Geometry.Path(shape).smoothed().takeIf { it.length > 520 * Engine.METRE } ?: return null
        }
        val (original, layout) = if (ring != null || zigzag != null) traced to input else
            Geometry.drawnWay(input, frame, traced, world, geo.hostStops, surveyed)
        val stops = order.map { i ->
            val station = stations[i]
            val point = Demo.WorldVector(points[i])
            val existing = world.stations.filter { !it.isDepot && (it.name == station.display || it.name == line.stops[i]) }
                .minByOrNull { (Demo.WorldVector(it.point) - point).length }
                ?.takeIf { (Demo.WorldVector(it.point) - point).length <= 450 * Engine.METRE }
            Build.Stop(station.display, point.plan, existing?.id, geo.demand(point.plan))
        }
        val laysStations = !options.joining || line.id in setOf("hanshin:HSN", "kintetsu:A")
        val (shared, moved) = if (options.whereItStood || !laysStations || ring != null || zigzag != null) original to emptyList()
            else Geometry.sharedEnds(original, layout, stops, world, options.besideThrough)
        // Decision 2549: and its four tracks clear of another line's piers.
        val path = quad?.let { QuadAside.DECLARED[it.line] }.orEmpty().fold(shared) { way, aside ->
            aside.moved(way, frame.worldPosition(aside.latitude, aside.longitude))
        }
        if (options.besideThrough && moved.none { it in 1 until stops.lastIndex }) return null
        val sections = if (line.id == "vr:KJA" && line.stops.toSet().containsAll(listOf("羅瓦涅米", "凱米耶爾維"))) {
            val short = Laying.End(path.nearest(frame.worldPosition(66.50644, 25.75578)).along, true)
            listOf(if (line.stops.first() == "羅瓦涅米") Laying.Section(short, null) else Laying.Section(null, short))
        } else emptyList()
        val heights = layout.stations.mapIndexed { i, s ->
            val platforms = stops[i].existing?.let { world.network.platformsOf(it) }.orEmpty()
            val height = platforms.firstOrNull()?.let { world.network.edge(it.edge) }?.let { world.network.node(it.from) }?.position?.z
            Stations.HeightData(geo.ground(s.point), stops[i].existing != null, height?.toDouble())
        }
        val holds = RealLineCrossingHold.of(line.id, world.acquisitions.map { it.realLine }.toSet())
        val drawing = Drawing(layout, path, timetable, heights, geo.carried(path), Laying.Connections(sections = sections), stops,
            geo.name, geo.color, geo.trainName, geo.rise ?: { request ->
                geo.profile(service, request, holds = { way -> holds.map { it.level(way, geo.ground, frame) } })
            }, geo.wet, geo.ground,
            surveyed = surveyed, text = geo.text, ring = ring, seamRise = geo.seamRise ?: { seam, a, b ->
                geo.profile(service, ProfileRequest(seam, emptyList(), emptyList(), line.rulingGrade, emptyList(), emptyList(), a), b)
            },
            depotPaths = surveyed.map { d -> Geometry.Path(d.points.map { it.vector() }) } + listOfNotNull(ring?.seam))
        if (zigzag != null) return drawing.copy(zigzag = zigzag, timetable = timetable.copy(signals = setOf("第一分道", "第二分道")))
        if (line.id == "jrkyushu:HH") return drawing.copy(timetable = timetable.copy(signals = timetable.signals + "立野折返線"))
        if (!options.joining) return drawing
        val joined = join(world, drawing, geo, frame, traced) ?: return null
        return joined.copy(carried = geo.carried(joined.path))
    }

    /**
     * Decision 2549 (iOS `isHemmedIn`): whether a line of the company's laid in a lane beside that of [spec] stands where
     * its fast tracks go: a Haruka bought while its lane was nearer. The line is then laid on two tracks, as it was.
     */
    fun isHemmedIn(spec: QuadTrackSpec, world: GameWorld, drawn: () -> Geometry.Path?): Boolean {
        val beside = OverseasMapsEngine.overseasCorridors.filterValues { lanes -> lanes.any { it.beside == spec.line } }.keys
        val edges = world.acquisitions.filter { it.realLine in beside }.flatMap { it.track.orEmpty() }
        if (edges.isEmpty()) return false
        val way = drawn() ?: return false
        // A lane's line passes over from one side to the other now and then; one in the way has one of its two tracks there all along.
        val away = edges.mapNotNull { edge ->
            world.network.geometry(edge)?.let { way.nearest(it.location(it.length / 2).position.plan.let { p -> CatalogWorldVector(p.x.toDouble(), p.y.toDouble()) }).away }
        }.filter { it <= LANE_REACH }
        val inTheWay = away.count { it < QuadExpressPair.ROOM }
        return 4 * inTheWay > away.size - inTheWay
    }

    /** `RealLineLaying.laneReach`. */
    private const val LANE_REACH = 40 * Engine.METRE

    enum class Problem { MISSING_DATA, OWNED, NEEDS_HOST, OUTSIDE, STATIONS, LAND, SECOND_TRACK, GRADE, LOOPS, OVERNIGHT, BUILD }
    class Trial(private val plan: Build.Acquisition, before: GameWorld, private val purchase: Build.Purchase) {
        // A snapshot is compared at pricing balance so a cash-only change can reuse a trial.
        private val original = before.deepCopy()

        fun built(candidate: Build.Acquisition, world: GameWorld): Build.Purchase? {
            if (candidate != plan || plan.clearing != null || original.clock != world.clock) return null
            val after = purchase.world
            if (after.placedBuildings.size != world.placedBuildings.size) return null
            val cost = GameEconomy.PRICING_BALANCE - after.economy.balance
            if (cost < Money.ZERO) return null
            val paid = world.economy.spend(cost) as? GameEconSpendOutcome.Done ?: return null
            val priced = world.deepCopy().also { it.economy = it.economy.fundedForPricing() }
            if (priced != original) return null
            return purchase.copy(world = after.deepCopy().also { it.economy = paid.economy })
        }
    }

    data class Offer(
        val line: Engine.RealBranchLine, val acquisition: Build.Acquisition? = null, val price: Build.Price? = null,
        val problem: Problem? = null, val error: GameError? = null, val attempted: Build.Acquisition? = null, val trial: Trial? = null,
    )

    fun buyingOrder(tiles: Set<ZoningTile>, owned: List<ZoningTile>): List<ZoningTile>? {
        val reached = owned.toMutableSet()
        val left = (tiles - reached).toSortedSet(MapExpansion.tileOrder)
        val order = mutableListOf<ZoningTile>()
        while (left.isNotEmpty()) {
            val tile = left.firstOrNull { MapExpansion.neighbours(it).any(reached::contains) } ?: return null
            left.remove(tile)
            reached.add(tile)
            order.add(tile)
        }
        return order
    }

    fun price(
        world: GameWorld, line: Engine.RealBranchLine, plan: Build.Acquisition, environment: Build.Environment,
    ): Offer {
        val probe = world.deepCopy()
        probe.economy = probe.economy.fundedForPricing()
        var current = plan
        while (true) {
            when (val result = Build.build(current, probe, environment)) {
                is GameErrorOutcome.Done -> return Offer(line, current, result.value.price, trial = Trial(current, probe, result.value))
                is GameErrorOutcome.Refused -> {
                    val error = result.error
                    val owned = world.mapExpansion?.owned
                    val tiles = current.tiles.orEmpty()
                    if (error is GameError.MapTileNotOwned && owned != null && error.tile !in tiles && error.tile !in owned) {
                        val order = buyingOrder((tiles + error.tile).toSet(), owned) ?: return Offer(line, problem = Problem.LAND)
                        current = current.copy(tiles = order)
                    } else return Offer(line, problem = Problem.BUILD, error = error, attempted = current)
                }
            }
        }
    }

    /** Lays [line] out; refused by the track it left when it was removed, once more with that taken up (decision 528). */
    fun offer(world: GameWorld, line: Engine.RealBranchLine, environment: Build.Environment, geo: Geography): Offer =
        RealLineAcquisitionRebuild.offer(world, line, environment, landCheckOnly = false) { on, whereItStood ->
            laidOffer(on, line, environment, geo, whereItStood)
        }

    private fun laidOffer(
        world: GameWorld, line: Engine.RealBranchLine, environment: Build.Environment, geo: Geography, whereItStood: Boolean,
    ): Offer {
        val sites = geo.depotCatalog?.bought(line.runsID, false, world.blockSections) ?: geo.depots
        val simple = geo.depotCatalog?.sites(line.runsID) ?: geo.depots
        val inputs = Offers.Inputs(
            hasTracedDepot = geo.depotCatalog != null && sites.any { it.traced != null },
            hasSecondLead = sites.any { it.traced?.secondLead != null },
            optionalDepot = simple.isNotEmpty() && simple.all { it.beyond == null && !it.endsCountedWithIt },
            hasHost = line.after != null, hasPlatformEnds = geo.stations.values.any { it.ends != null },
            hasTrackLeft = RealLineAcquisitionRebuild.left(world, line) != null, sharesIslands = geo.islands.isNotEmpty(),
        )
        val options = Offers.Options(realDepots = environment.laysRealDepots, whereItStood = whereItStood)
        val laid = offer(world, line, environment, inputs, options) { drawing(world, line, geo, it) }
        // Decision 2549: a line whose fast trains' own tracks do not fit here is laid on two, its stopping trains only.
        if (laid.acquisition != null || QuadTrackSpec.declared(line.id)?.laysExpressPair(line.stops) != true) return laid
        return offer(world, line, environment, inputs, options.copy(expressPairs = false)) { drawing(world, line, geo, it) }.takeIf { it.acquisition != null } ?: laid
    }

    fun offer(
        world: GameWorld, line: Engine.RealBranchLine, environment: Build.Environment, inputs: Offers.Inputs,
        options: Offers.Options = Offers.Options(), drawing: (Offers.Options) -> Drawing?,
    ): Offer = Offers.laidOffer(line, inputs, options) { o, following ->
        fun refused(problem: Problem) = Offers.Attempt(Offer(line, problem = problem), false)
        val source = drawing(o) ?: return@laidOffer refused(Problem.MISSING_DATA)
        if (world.acquisitions.any { it.realLine == line.id }) return@laidOffer refused(Problem.OWNED)
        if (line.id == "sanyoshinkansen:SY" && line.after == null) return@laidOffer refused(Problem.NEEDS_HOST)
        val turns = source.layout.turningStops()
        val d = if (turns.isEmpty() || source.details.folds.isNotEmpty()) source else {
            val folded = source.layout.fold(source.path) ?: return@laidOffer refused(Problem.STATIONS)
            val at = turns.zip(folded.stops).toMap()
            source.copy(path = folded.path, layout = source.layout.copy(stations = source.layout.stations.mapIndexed { i, data ->
                data.copy(folded = at[i])
            }), details = source.details.copy(folds = folded.folds, besideFolds = folded.beside))
        }
        val input = d.layout
        val service = input.line
        if (input.stations.size != service.stops.size || input.stations.size < 2 || input.stations.any { !WorldBoundsEngine.contains(world.bounds, it.point.plan) }) {
            return@laidOffer refused(Problem.OUTSIDE)
        }
        val path = d.path
        val raw = if (d.zigzag != null) Laying.zigzagPositions(input, d.zigzag)
            else input.positions(path, o.align) ?: return@laidOffer refused(Problem.STATIONS)
        val positions = raw.map { p ->
            val fold = d.details.folds.firstOrNull { p.at in it.turnout..it.tail }
            if (fold == null) p else p.copy(level = fold.turnout..fold.onward)
        }
        val tiles = world.mapExpansion?.let { map ->
            val wanted = Geometry.samples(d.zigzag?.paths ?: (listOf(path) + d.depotPaths)).map { MapExpansion.tile(it) }
                .filter { it.row in 0 until MapExpansion.rows(world.bounds) && it.column in 0 until MapExpansion.columns(world.bounds) }.toSet()
            val order = buyingOrder(wanted, map.owned) ?: return@laidOffer refused(Problem.LAND)
            if (inputs.landCheckOnly) return@laidOffer Offers.Attempt(Offer(line), false, problem = false)
            order.ifEmpty { null }
        }
        if (d.zigzag != null) {
            val tracks = Laying.zigzagTracks(d, d.zigzag, positions) ?: return@laidOffer refused(Problem.GRADE)
            val stops = d.stops.mapIndexed { i, stop ->
                val signal = service.stops[i] in d.timetable.signals
                stop.copy(at = d.zigzag.paths[d.zigzag.legs[i]].point(positions[i].at).plan,
                    existing = stop.existing.takeUnless { signal }, signal = true.takeIf { signal })
            }
            val starts = starts(service, input.real, d.timetable.overnight, positions, tracks.platforms, emptyList(), emptyList(), d.trainName)
                ?: return@laidOffer refused(Problem.OVERNIGHT)
            val plan = Build.Acquisition(line.id, tracks.pieces, stops, tracks.platforms, d.name, d.color, d.timetable.calls.map { it.run },
                starts, line.cars, line.trainType, d.timetable.dailyRiders(service), tiles,
                line.tier.takeUnless { it == LineAcquisitionEngine.Tier.BRANCH })
            val offer = price(world, line, plan, environment)
            return@laidOffer Offers.Attempt(offer, offer.acquisition != null)
        }
        val heights = if (!line.isRing) {
            Stations.heights(service, positions.map { it.at }, d.heights, d.carried, o.shared, following, world.ground.isMapped)
        } else positions.mapIndexed { i, p ->
            val raised = o.shared && d.stops[i].existing != null || Engine.isRaised(p.at, positions.getOrNull(i - 1)?.at,
                positions.getOrNull(i + 1)?.at, d.carried)
            val high = if (line.tier == LineAcquisitionEngine.Tier.METRO) Ground.carriedHeight else 8 * Engine.METRE
            val low = d.ground(path.point(p.at)) + if (raised) high else -Ground.stationReach
            Stations.Height(low, low + 2 * Ground.stationReach, false, false)
        }
        val followed = heights.indices.filter { heights[it].followed }.toSet()
        fun failure(problem: Problem) = refused(problem).copy(followed = followed)
        val surveySites = if (d.surveyed.isEmpty()) null else {
            val depotPath = Depot.Path(path.points.map { it.depotPoint() })
            Laying.Sites(d.surveyed.mapNotNull { it.turnout(depotPath, line.isRing) }, path.length,
                positions.flatMap { p -> p.loops.map { it.range } })
        }
        val connections = d.connections.copy(
            first = positions.first().scissors?.join ?: d.connections.first,
            last = positions.last().scissors?.join ?: d.connections.last,
            sites = (surveySites ?: d.connections.sites).takeIf { o.depot },
            throatTurnouts = d.connections.throatTurnouts + surveySites?.list.orEmpty().filter { it.throat }.map { it.root },
            occupied = d.connections.occupied + positions.mapNotNull { it.scissors?.span },
        )
        val initial = if (line.isRing) {
            if (positions.first().station.start <= 30 * Engine.METRE ||
                positions.last().station.endInclusive >= path.length - 30 * Engine.METRE) return@laidOffer failure(Problem.STATIONS)
            if (!o.depot || d.ring == null) return@laidOffer failure(Problem.OVERNIGHT)
            val second = Laying.Second(0.0, path.length, 0.0, 0.0, positions.indices)
            val turnouts = connections.sites?.let { Laying.ringTurnouts(it, positions.map { p -> p.station }) }.orEmpty()
            Laying.Junctions(listOf(second), emptyList(), emptyList(), turnouts.flatMap { it.marks }, turnouts)
        } else Laying.junctions(input, positions, d.timetable.turning(service), connections)
            ?: return@laidOffer failure(Problem.SECOND_TRACK)
        val leads = if (o.secondLeads && initial.turnouts.isNotEmpty()) secondLeads(d, positions, initial) else initial
        val junctions = Laying.throatCrossovers(leads, positions, service.keepsRight)
        var crossings = emptyList<Geometry.Level>()
        val held = junctions.turnouts.flatMap { t ->
            listOfNotNull(t.marks.first()..t.marks.last(), t.second?.reach)
        }
        fun profile(grade: Double, gentler: List<Geometry.GradeLimit>) = d.rise(
            ProfileRequest(path, positions, heights, grade, crossings, gentler, held = held, parting = d.details.parting),
        )
        fun choose() = line.risingGrades.firstNotNullOfOrNull { grade -> profile(grade, emptyList())?.let { grade to it } }
        var selected = choose() ?: return@laidOffer failure(Problem.GRADE)
        if (o.clearing) {
            val edges = world.network.edges.mapNotNull { edge ->
                val a = world.network.node(edge.from) ?: return@mapNotNull null
                val b = world.network.node(edge.to) ?: return@mapNotNull null
                TrackGeometry.of(a.position, b.position, edge.curve, edge.profile)?.let { Geometry.Edge(it, edge.sectionSpans) }
            }
            val gradeClearance = o.grades && line.system in inputs.gradedSystems
            val before = selected.second
            fun levels(right: Double) = Geometry.crossingLevels(
                edges, path, { before.node(it).toDouble() }, if (gradeClearance) d.ground else null, right,
            ).filterNot { level ->
                (input.joined && level.along <= (if (line.id == "hanshin:HSN") 100 else 30) * Engine.METRE) ||
                    positions.indices.any { i ->
                        val storey = d.heights[i].storeyHeight
                        storey != null && level.along in positions[i].level && storey in (level.from - 2 * Engine.METRE)..(level.to + 2 * Engine.METRE)
                    }
            }
            crossings = levels(Geometry.CROSSING_REACH)
            if (crossings.isEmpty()) return@laidOffer failure(Problem.GRADE)
            selected = choose() ?: return@laidOffer failure(Problem.GRADE)
            // Decision 2386: an airport line over the other's all but along it
            // cannot stay as high as that one climbs beside it to the station
            // they share: then only over what of it lies under its two tracks.
            if (line.partsFromItsDrawing && input.joined &&
                crossings.any { selected.second.node(it.along) < it.from - 2 * Engine.METRE }) {
                val all = crossings
                crossings = levels(Geometry.CROSSING_REACH - 5 * Engine.METRE)
                val over = if (crossings.isEmpty()) null else choose()
                if (over != null) selected = over else crossings = all
            }
        }
        val tracks = if (line.isRing) {
            val ring = requireNotNull(d.ring)
            val a = selected.second.node(path.length)
            val b = selected.second.node(0.0)
            fun close(first: Long, last: Long) = if (d.seamRise != null) d.seamRise.invoke(ring.seam, first, last)
                else Geometry.LevelRise(first).takeIf { first == last }
            val seam = close(a, b) ?: listOf(maxOf(a, b).toDouble(), (a + b) / 2.0, minOf(a, b).toDouble()).firstNotNullOfOrNull { h ->
                val tied = d.rise(ProfileRequest(path, positions, heights, line.rulingGrade, crossings, emptyList(), tied = h))
                    ?: return@firstNotNullOfOrNull null
                close(tied.node(path.length), tied.node(0.0))?.also { selected = line.rulingGrade to tied }
            } ?: return@laidOffer failure(Problem.GRADE)
            Laying.ringTracks(ring, positions, junctions, selected.second, seam) ?: return@laidOffer failure(Problem.LOOPS)
        } else Laying.tracks(input, path, positions, junctions, d.connections.leavesThrough, d.extraMarks, selected.first, selected.second, d.details) {
            profile(selected.first, it)
        } ?: return@laidOffer failure(Problem.LOOPS)
        val stops = d.stops.mapIndexed { i, stop ->
            val signal = service.stops[i] in d.timetable.signals
            val point = Geometry.dryStop(path, positions[i].at, line.system) { world.ground.isMapped && d.wet(it) }
            stop.copy(at = point, existing = if (signal) null else stop.existing, signal = true.takeIf { signal })
        }
        val pieces = (tracks.pieces + d.depotPieces).toMutableList()
        val yards = if (!o.depot || d.surveyed.isEmpty()) d.yards else
            layDepots(d, junctions.turnouts, pieces, selected.second) ?: return@laidOffer failure(Problem.OVERNIGHT)
        if (line.isRing && yards.isEmpty()) return@laidOffer failure(Problem.OVERNIGHT)
        val staged = joinedStarts(world, d, yards, stops) ?: return@laidOffer failure(Problem.OVERNIGHT)
        val expresses = d.timetable.expressOvernight.toSortedMap().flatMap { (name, counts) ->
            // Decision 2549: one to a fast track's platform, facing the way its trains run, and at an end to the one it runs into.
            listOf(true, false).zip(counts).filter { it.second > 0 }.map { (up, count) ->
                val at = tracks.express(service.stops.indexOf(name), up)?.at?.takeIf { count == 1 } ?: return@laidOffer failure(Problem.OVERNIGHT)
                Build.Start("", at, up)
            }
        }
        val starts = starts(service, input.real, staged.timetable.overnight, positions, tracks.stopping, yards, staged.elsewhere, d.trainName, expresses)
            ?: return@laidOffer failure(Problem.OVERNIGHT)
        val plan = Build.Acquisition(
            line.id, pieces, d.before + stops, tracks.platforms.map { it.copy(stop = it.stop + d.before.size) },
            d.name, d.color, staged.timetable.lineRuns(service, yards), starts, line.cars, line.trainType, if (line.isRing) minOf(1000L * stops.size, LineAcquisitionEngine.MAXIMUM_DAILY_RIDERS) else d.timetable.dailyRiders(service),
            tiles, line.tier.takeUnless { it == LineAcquisitionEngine.Tier.BRANCH }, yards.firstOrNull()?.depot,
            yards.drop(1).map { it.depot }.ifEmpty { null }, ring = true.takeIf { line.isRing }, joins = d.joins, through = d.through,
            blockSections = true.takeIf { !world.blockSections && line.id in Engine.turnsBlockSectionsOn },
        )
        val offer = price(world, line, plan, environment)
        val conflict = when (offer.error) {
            is GameError.TrackConflict -> true
            is GameError.TrackTooClose -> d.sharesLane || ((line.standsOnItsOwnPoints || line.isTRATrunkLine) && stops.any { it.existing != null })
            else -> false
        }
        Offers.Attempt(offer, offer.acquisition != null, offer.problem != null, conflict, followed)
    }.value
}

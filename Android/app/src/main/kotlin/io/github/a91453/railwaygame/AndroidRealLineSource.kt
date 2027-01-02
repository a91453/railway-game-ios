package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.GameWorldEngine.LineID
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.RealBranchLine
import java.io.File
import java.io.IOException
import java.util.IdentityHashMap
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt
import io.github.a91453.railwaygame.LineAcquisitionEngine as Ledger
import io.github.a91453.railwaygame.RealLineAcquisitionBuild as Build
import io.github.a91453.railwaygame.RealLineAcquisitionEngine as Engine
import io.github.a91453.railwaygame.RealLineAcquisitionGeometry as Geometry
import io.github.a91453.railwaygame.RealLineAcquisitionOffers as Offers
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning as Planning
import io.github.a91453.railwaygame.RealLineAcquisitionStations as Stations
import io.github.a91453.railwaygame.RealLineDepotEngine as Depot
import io.github.a91453.railwaygame.RealLineDepotTraceEngine as Trace
import io.github.a91453.railwaygame.RealLineDepotTracesEngine as Surveys
import io.github.a91453.railwaygame.RealLineDepotTracesTHSREngine as HighSpeedSurveys
import io.github.a91453.railwaygame.RealLineDepotTracesTandemEngine as MoreSurveys

/** The maps with real railways, and the [folder] of `MapPacks/` theirs lie in; Taiwan's come with the game. */
internal enum class RealRailwayMap(val folder: String?, private val latitudes: ClosedRange<Double>, private val longitudes: ClosedRange<Double>) {
    TAIWAN(null, 21.5..26.5, 118.0..122.5),
    HONG_KONG("hongkong", 22.0..22.7, 113.7..114.6),
    KYUSHU("fukuoka", 30.0..35.0, 128.5..132.6),
    KANSAI("kansai", 33.3..36.0, 134.0..137.0),
    ROVANIEMI("rovaniemi", 65.5..67.5, 24.0..29.0),
    ;

    companion object {
        /** The map the world is a piece of, by where it lies; `null` for a blank one's and any other place's. */
        fun of(world: GameWorld): RealRailwayMap? {
            val anchor = world.geoAnchor ?: return null
            val at = CatalogGeoAnchor(anchor.latitude, anchor.longitude)
            return entries.firstOrNull { at.latitudeDegrees in it.latitudes && at.longitudeDegrees in it.longitudes }
        }
    }
}

/** Where the real railways' files are read; `null` for one that is not on the device. */
internal fun interface RealRailwayFiles {
    fun read(map: RealRailwayMap, name: String): ByteArray?

    companion object {
        const val ASSETS = "realrailways"

        /**
         * On a phone: Taiwan's among the app's own assets, [asset], and another map's in the pack Play
         * downloaded, [packs] by its name, or copied into [managed].
         */
        fun onDevice(asset: (String) -> ByteArray?, managed: File?, packs: () -> Map<String, File>) = RealRailwayFiles { map, name ->
            try {
                val folder = map.folder ?: return@RealRailwayFiles asset("$ASSETS/$name")
                RegionalBasemapPackLocator.candidates(BasemapPackFolder(folder), name, managed, packs()).firstOrNull { it.isFile }?.readBytes()
            } catch (_: IOException) {
                null
            } catch (_: SecurityException) {
                null
            }
        }
    }
}

/**
 * Decision 2291: the real lines for sale on Android, from the iOS app's own files. A map's railways
 * are read off the game's thread when its lines are first looked at, and only the map in play's are
 * kept; until then, or where its pack is not on the device or not whole, nothing is for sale.
 */
internal class AndroidRealLineSource(
    private val files: RealRailwayFiles, private val language: () -> AdvisorLanguage,
    private val background: (() -> Unit) -> Unit, private val problem: (String) -> Unit = {},
    override val environment: Build.Environment = AndroidRealLineEnvironment,
) : RealLineSource {
    private class Loaded(val map: RealRailwayMap, val data: RealRailwayData)
    private class Placed(val data: RealRailwayData, val anchor: GeoAnchor, val bounds: CatalogWorldBounds, val frame: CatalogWorldFrame) {
        val traces by lazy { RealRailwayTracesEngine(data, frame, bounds) }
    }

    private val lock = Any()
    @Volatile private var loaded: Loaded? = null
    private var loading: RealRailwayMap? = null
    private var placed: Placed? = null

    @Volatile override var railways = 0L
        private set

    override fun prepare(world: GameWorld, done: () -> Unit): Boolean {
        val map = RealRailwayMap.of(world) ?: return false
        synchronized(lock) {
            if (loaded?.map == map) return false
            // The one who asked first is told when it is in.
            if (loading == map) return true
            loading = map
        }
        background {
            val data = read(map)
            val current = synchronized(lock) {
                // Another map was opened meanwhile: its own railways are on their way.
                if (loading != map) return@synchronized false
                loading = null
                if (data != null) keep(map, data)
                true
            }
            if (current) done()
        }
        return true
    }

    /** Only one map's railways at a time: Kyushu's timetables alone are some megabytes. */
    private fun keep(map: RealRailwayMap, data: RealRailwayData) {
        loaded = Loaded(map, data)
        placed = null
        railways++
    }

    private fun read(map: RealRailwayMap): RealRailwayData? = try {
        RealRailwayData.read(map == RealRailwayMap.TAIWAN, { files.read(map, it) }, { files.read(RealRailwayMap.TAIWAN, it) })
    } catch (wrong: Exception) {
        // Whatever is wrong with a pack, its map is sold the plainer lines it always was.
        problem("${map.name}: ${wrong.message}")
        null
    }

    private fun placed(world: GameWorld): Placed? {
        val anchor = world.geoAnchor ?: return null
        val map = RealRailwayMap.of(world)
        val bounds = world.geoAnchorBounds ?: world.bounds
        synchronized(lock) {
            val data = loaded?.takeIf { it.map == map }?.data ?: return null
            placed?.takeIf { it.data === data && it.anchor == anchor && it.bounds == bounds }?.let { return it }
            return Placed(data, anchor, bounds, CatalogWorldFrame(CatalogGeoAnchor(anchor.latitude, anchor.longitude), bounds)).also { placed = it }
        }
    }

    override fun sale(world: GameWorld): Offers.Sale {
        val at = placed(world) ?: return Offers.Sale(emptyList(), emptyList(), false, emptyList())
        return sale(world, at)
    }

    private fun sale(world: GameWorld, at: Placed): Offers.Sale {
        fun point(system: String, name: String) = at.data.stations["$system|$name"]?.point?.let { at.frame.worldPosition(it.latitude, it.longitude) }
        val runs = { lines: Map<String, RealLineRuns> -> lines.mapValues { (_, line) -> Offers.Runs(line.stops, line.ring) } }
        return Offers.workOutRealLineSale(
            runs(at.data.branchRuns), runs(at.data.metroRuns.filterKeys { it.substringBefore(' ') !in ON_ANOTHERS_TRACK }), world.acquisitions.mapTo(HashSet()) { it.realLine }, Engine.sellsHighSpeedRail(world),
            onMap = { system, name -> point(system, name)?.let { WorldBoundsEngine.contains(world.bounds, it.plan) } == true },
            junctionDistance = distance@{ host, system, first ->
                val here = point(system, first) ?: return@distance null
                val line = world.acquisitions.firstOrNull { it.realLine == host }?.line?.let { GameWorldEngine.line(world, LineID(it)) } ?: return@distance null
                line.stops.mapNotNull { GameWorldEngine.station(world, it)?.point }
                    .minOfOrNull { sqrt((it.x - here.x) * (it.x - here.x) + (it.y - here.y) * (it.y - here.y)) } ?: Double.POSITIVE_INFINITY
            },
        )
    }

    override fun offer(world: GameWorld, line: RealBranchLine): Planning.Offer {
        val at = placed(world) ?: return Planning.Offer(line, problem = Planning.Problem.MISSING_DATA)
        // `RealBranchLine.sold(in:)`: from where it parts from a line bought since the list was made.
        val sold = sale(world, at).lines.firstOrNull { it.id == line.id } ?: line
        val geography = geography(world, sold, at) ?: return Planning.Offer(sold, problem = Planning.Problem.MISSING_DATA)
        return Planning.offer(world, sold, environment, geography)
    }

    private fun geography(world: GameWorld, line: RealBranchLine, at: Placed): Planning.Geography? {
        val data = at.data
        val laid = (if (line.isUrban) data.metroRuns(line.runsID, line.after) else data.branchRuns[line.network]) ?: return null
        val runs = joinedTracks(line, laid, data)
        val language = language()
        val key = "${line.system}|${line.network}"
        val own = if (line.standsOnItsOwnPoints) data.stops[key].orEmpty() else emptyMap()
        fun shown(name: String) = data.stations["${line.system}|$name"]?.name(language) ?: name
        val stations = HashMap<String, Planning.GeographicStop>()
        for (name in runs.stops) {
            val point = own[name] ?: data.stations["${line.system}|$name"]?.point ?: return null
            val tra = data.traStations.takeIf { line.isTRATrunkLine }
            stations[name] = Planning.GeographicStop(
                point, runs.tracks[name] ?: 1, shown(name), data.platformEnds["${line.id}|$name"], tra?.tier(name), tra?.platformMetres(name),
            )
        }
        val hostStops = line.after?.let { data.metroRuns[it]?.stops }.orEmpty()
        // A line laid beside the one it shares its first stations with looks as much further for its viaducts.
        val parts = line.stops.indices.toList().dropLast(1).firstOrNull { line.stops[it + 1] !in hostStops } ?: 0
        val reach = RealRailStructuresEngine.REACH + if (line.after != null && parts > 0) BESIDE else 0.0
        val structures = RealRailStructuresEngine(data.structures, line.system, at.frame)
        val stretches = IdentityHashMap<Geometry.Path, List<Engine.Carried>>()
        val riders = HashMap<String, Long>()
        for (name in line.stops) data.riders(line.system, name)?.let { riders[name] = it }
        val network = if (line.id == "kyushushinkansen:KS2") "KS" else line.network
        val drawn = data.lines.firstOrNull { if (line.isUrban) it.key == "${line.system}|$network" else it.system == line.system && it.name.startsWith(line.chinese) }
        fun shape(of: String) = data.lines.firstOrNull { it.key == of }?.points.orEmpty()
        val name = RealLineAcquisitionText(language).name(line)
        val whole = Planning.Geography(
            stations = stations, shape = if (line.isRing) shape(key) else emptyList(),
            timetable = Planning.Timetable(runs.calls(), runs.overnight, riders, expressOvernight = runs.expressOvernight), name = name,
            trainName = { language.pick("$name Train $it", "${name}列車 $it", "$name ${it}列車") },
            demand = { AndroidRealLineEnvironment.CITY_DEMAND }, ground = { AndroidRealLineEnvironment.ground(world, it.plan).toDouble() },
            wet = { false }, traces = at.traces, color = drawn?.let { RealRailwayColours.of(it.system, it.key) },
            islands = RealStationPlatformTypes.island.takeUnless { line.isUrban }.orEmpty(), hostStops = hostStops,
            mountainShapes = if (line.isForestRailway) listOf("AFR_MAIN", "AFR_SHENMU").associateWith { shape("afr_sched|$it") } else emptyMap(),
            depotCatalog = depots, text = { english, chinese -> language.pick(english, chinese, chinese) },
            carried = { way -> stretches.getOrPut(way) { structures.stretches(way, reach) } }, shown = ::shown,
            place = { data.stations["${line.system}|$it"]?.point },
        )
        val leaves = line.leavesAt ?: return whole
        // Laid from the other line's track, its trains run the whole line's timetable (decisions 1067 and 1255).
        val full = data.metroRuns["${line.id} through ${line.after}"] ?: data.metroRuns[line.id] ?: return whole
        if (leaves !in full.stops) return whole
        val joined = stations.mapValues { (name, stop) -> if (name == line.stops.first()) stop else stop.copy(tracks = max(stop.tracks, full.tracks[name] ?: 1)) }
        return whole.copy(
            fullStops = full.stops,
            whenJoining = whole.copy(
                stations = joined, fullStops = full.stops,
                timetable = whole.timetable.copy(overnight = full.overnight, joined = full.calls()),
            ),
        )
    }

    /** `RealBranchLine.joinedTracks(_:in:)`: room at this line's ends for the trains of a line that will run on to them. */
    private fun joinedTracks(line: RealBranchLine, runs: RealLineRuns, data: RealRailwayData): RealLineRuns {
        if (!line.isUrban || line.after != null) return runs
        val tracks = runs.tracks.toMutableMap()
        for (other in Engine.urbanLines + Engine.overseasLines) {
            if (other.shares != line.id) continue
            val id = "${Engine.dataSystem(other.system)}:${other.network}"
            if (other.line(emptyList(), line.id).leavesAt == null) continue
            val full = data.metroRuns["$id through ${line.id}"] ?: data.metroRuns[id] ?: continue
            for (name in setOf(runs.stops.first(), runs.stops.last())) {
                val theirs = full.overnight[name]?.takeIf { it > 0 } ?: continue
                val own = runs.tracks[name] ?: 1
                tracks[name] = max(own, min(1 + Stations.mostEndLoops(line, name), max(own, runs.overnight[name] ?: 0) + theirs))
            }
        }
        return runs.with(tracks)
    }

    companion object {
        /** `RealLineAcquisition.besideOffset`. */
        private const val BESIDE = 30 * Engine.METRE

        /**
         * The Airport Express and Haruka run on the Tung Chung and Kansai Airport lines' own track
         * (`SharedCorridorSpec.declared`), which is not laid on Android yet: beside the line they
         * share it with they cannot be bought, and one line of a group that cannot be stops them all.
         * The plainer lines of the same names stay for sale instead.
         */
        val ON_ANOTHERS_TRACK = setOf("hkmtr:AEL", "jrwest:HRK")

        private fun Surveys.Point.geo() = Depot.Geo(latitude, longitude)
        private fun site(from: Surveys.RealLineDepotSite) = Depot.Site(
            from.line, from.english, from.chinese, from.junction.geo(), Depot.Yard(from.yard.first.geo(), from.yard.second.geo()),
            from.sidings, from.beyond, from.compact, stablesFor = from.stablesFor, sidingCars = from.sidingCars,
            standsClearOfItsCrossover = from.standsClearOfItsCrossover, tandem = from.tandem,
            traced = Trace.Trace(
                from.traced.root,
                from.traced.nodes.map { Trace.Node(it.latitude, it.longitude, Trace.Level.valueOf(it.level.name)) },
                from.traced.berths.map { Trace.Berth(it.way, it.nodes) },
            ),
            farCrossoverFurther = from.farCrossoverFurther, throatTurnout = from.throatTurnout,
        )

        /** Every depot of the lines for sale; the twelve a purchase lays on their real tracks as OpenStreetMap has them. */
        val depots: Depot.Catalog by lazy {
            val surveyed = mapOf(
                "ankengOnRealTracks" to Surveys.ankengOnRealTracks, "daliaoOnRealTracks" to Surveys.daliaoOnRealTracks,
                "beitunOnRealTracks" to Surveys.beitunOnRealTracks, "hakataGeneralOnRealTracks" to Surveys.hakataGeneralOnRealTracks,
                "neihuOnRealTracks" to MoreSurveys.neihuOnRealTracks, "muzhaOnRealTracks" to MoreSurveys.muzhaOnRealTracks,
                "danhaiOnRealTracks" to MoreSurveys.danhaiOnRealTracks, "tomiaiOnRealTracks" to MoreSurveys.tomiaiOnRealTracks,
                "hinenoOnRealTracks" to MoreSurveys.hinenoOnRealTracks, "thsrWuriOnRealTracks" to HighSpeedSurveys.thsrWuriOnRealTracks,
                "thsrZuoyingOnRealTracks" to HighSpeedSurveys.thsrZuoyingOnRealTracks, "thsrYanchaoOnRealTracks" to HighSpeedSurveys.thsrYanchaoOnRealTracks,
            ).mapValues { (_, survey) -> site(survey) }
            Depot.Catalog(surveyed::getValue)
        }
    }
}

/** What a purchase asks of the rest of the game: Android's maps are level land at 6 m, with no water and no land read in. */
internal object AndroidRealLineEnvironment : Build.Environment {
    private const val GROUND_METRES: Short = 6

    /** `StationDemand.cityDefault`; every new Android game's land sets it instead. */
    val CITY_DEMAND = StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 10_000)

    /** The ground's height, 6 m where the world has not read it yet, as [readGround] will lay it. */
    fun ground(world: GameWorld, at: CatalogPlanPoint): Long =
        if (!world.ground.isMapped) 0L else world.ground.height(at) ?: (GROUND_METRES * LandBlocksEngine.UNITS_PER_METRE)

    /** `ensureGroundBlocks` of GameCoreC: every block the track crosses or comes near, level at 6 m where none was read. */
    override fun readGround(world: GameWorld, points: List<CatalogPlanPoint>): GameErrorOutcome<Unit> {
        if (!world.ground.isMapped) return GameErrorOutcome.Done(Unit)
        val half = LandBlocksEngine.BLOCK_LENGTH / 2
        val near = LinkedHashSet<CatalogPlanPoint>()
        fun add(p: CatalogPlanPoint) {
            near += p
            near += CatalogPlanPoint(p.x + half, p.y)
            near += CatalogPlanPoint(p.x - half, p.y)
            near += CatalogPlanPoint(p.x, p.y + half)
            near += CatalogPlanPoint(p.x, p.y - half)
        }
        for ((i, a) in points.withIndex()) {
            add(a)
            val b = points.getOrNull(i + 1) ?: continue
            val dx = b.x - a.x
            val dy = b.y - a.y
            val steps = max(1L, sqrt(dx.toDouble() * dx + dy.toDouble() * dy).toLong() / half)
            for (step in 1 until steps) add(CatalogPlanPoint(a.x + dx * step / steps, a.y + dy * step / steps))
        }
        val missing = GroundEngine.missingBlocks(world.ground, world.bounds, near.toList())
        if (missing.isEmpty()) return GameErrorOutcome.Done(Unit)
        val level = List(GroundBlock.SIDE * GroundBlock.SIDE) { GROUND_METRES }
        return when (val laid = GroundEngine.setGround(world.ground, world.bounds, world.network.edges.isNotEmpty(), missing.mapNotNull { GroundBlock.of(it, level) })) {
            is LandBlockOutcome.Done -> {
                world.ground = laid.value
                GameErrorOutcome.Done(Unit)
            }
            is LandBlockOutcome.Refused -> GameErrorOutcome.Refused(GameError.InvalidGround)
        }
    }

    override fun readLand(world: GameWorld) = Unit

    /** No Android map is bought a tile at a time: a game from elsewhere that is has to own the line's land first. */
    override fun buyTile(world: GameWorld, tile: ZoningTile): GameErrorOutcome<Unit> = GameErrorOutcome.Refused(GameError.MapTileNotOwned(tile))

    /** `GameWorld.layStateTrack(_:)` (decision 828): the state pays for the track, and only for it. */
    override fun stateTrack(world: GameWorld, lay: () -> Unit): GameErrorOutcome<Unit> {
        fun snapshot() = Ledger.WorldSnapshot(
            now = world.clock.now, economy = world.economy, ruleModifiers = world.ruleModifiers, accounts = world.accounts,
            nextEdgeNumber = world.network.nextEdgeNumber,
        )
        val laid = Ledger.layStateTrack(snapshot()) { prepared ->
            world.economy = prepared.economy
            lay()
            Ledger.BodyOutcome.Ok(snapshot())
        }
        world.economy = laid.world.economy
        world.accounts = laid.world.accounts
        return GameErrorOutcome.Done(Unit)
    }

    override fun stationDemand(world: GameWorld, station: StationID, demand: StationDemand): GameErrorOutcome<Unit> {
        if (!demand.isValid) return GameErrorOutcome.Refused(GameError.InvalidStationDemand)
        val at = world.passengers.indexOfFirst { it.station >= station.rawValue }.let { if (it < 0) world.passengers.size else it }
        val known = world.passengers.getOrNull(at)?.takeIf { it.station == station.rawValue }
        val record = (known ?: StationPassengers(station.rawValue)).with(demand = demand)
        if (known != null) world.passengers[at] = record else world.passengers.add(at, record)
        world.clearPassengerPlan()
        return GameErrorOutcome.Done(Unit)
    }

    override fun kyushuFares(world: GameWorld) = KyushuShinkansenFaresEngine.apply(world)

    /** The through trains onto another line and the shared corridors are not laid on Android yet (decision 2214): no plan asks for them. */
    override fun throughRoutes(
        world: GameWorld, plan: Build.Acquisition, stations: List<StationID>, platforms: Map<Int, List<TrackPlatform>>,
    ): GameErrorOutcome<List<LineRoutePreferenceEngine.LineRoutePreference>> = GameErrorOutcome.Done(emptyList())

    override fun corridorPlatforms(world: GameWorld, plan: Build.Acquisition, stations: List<StationID>): List<TrackPlatform> = emptyList()

    override fun updateCorridors(world: GameWorld, plan: Build.Acquisition, line: LineID, before: GameWorld): GameErrorOutcome<Unit> =
        GameErrorOutcome.Done(Unit)
}

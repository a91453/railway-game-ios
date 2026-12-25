package io.github.a91453.railwaygame

import java.math.BigInteger

/*
 * Decision 2161 (iOS decision 1805): how loud the trains of the lines are on
 * each 64 m cell near the track, in "game decibels", and how many of the trains
 * near a station burn fuel. A 1:1 port of GameCore's `City/RailNoise.swift`.
 *
 * Whole numbers throughout: levels are tenths of a decibel (640 is 64.0 dB),
 * distances world units (64 a metre), and levels are added and divided through
 * one table of energies ([RailNoiseRules.ENERGY]). A cell hears each edge once,
 * from the nearest of its 16 m pricing lengths:
 *
 *     level = L25 of its trains + the structure there
 *           - the noise barrier on that side
 *           - 10 log10(d / 25 m)   (15 over soft ground)
 *
 * GameCore stays the one authority, and nothing in the app reads this yet. What
 * other Swift files work out is given by the caller: a line's journeys and the
 * trains its levels need ([RailNoiseStream]), and the way between two calls
 * ([RailNoisePaths]). The rest of the track is [EmptyRunPlatNetwork] and
 * [TrackClearanceNetwork]. Change iOS first: the tests read the Swift source.
 */

// region The trains

/** What moves a train (iOS `TrainTraction`), and how loud 100 of them a day are 25 m away, in tenths of a decibel. */
internal enum class RailNoiseTraction(val l25: Int) {
    RUBBER_TYRE(600),
    ELECTRIC_MULTIPLE(640),
    ELECTRIC_LOCO_HAULED(670),
    DIESEL_MULTIPLE(690),
    DIESEL_LOCO_HAULED(720),
    STEAM(730),
    HIGH_SPEED(680),
    ;

    /** Whether it burns fuel on the train. */
    val isDieselOrSteam: Boolean get() = this == DIESEL_MULTIPLE || this == DIESEL_LOCO_HAULED || this == STEAM

    companion object {
        /** What moves a train of [type]; an electric multiple unit's for the standard car, `null`. */
        fun of(type: RollingStockType?): RailNoiseTraction = when (type) {
            RollingStockType.APM, RollingStockType.MONORAIL, RollingStockType.SKY_RAIL -> RUBBER_TYRE
            RollingStockType.E200_CHU_KUANG, RollingStockType.E500_CHU_KUANG, RollingStockType.MING_RI,
            RollingStockType.FORMOSA_STAR, RollingStockType.PUSH_PULL,
            -> ELECTRIC_LOCO_HAULED
            RollingStockType.DR1000, RollingStockType.DR3100 -> DIESEL_MULTIPLE
            RollingStockType.R100_CHU_KUANG, RollingStockType.R200_CHU_KUANG, RollingStockType.BLUE_TRAIN,
            RollingStockType.ALISHAN,
            -> DIESEL_LOCO_HAULED
            RollingStockType.STEAM, RollingStockType.MIDSUMMER_FORMOSA -> STEAM
            RollingStockType.HIGH_SPEED -> HIGH_SPEED
            else -> ELECTRIC_MULTIPLE
        }
    }
}

/** How much of a noise barrier a side of the track has (iOS `NoiseBarrierRank`). */
internal enum class RailNoiseBarrierRank(private val loss: Int, private val highRiseLoss: Int) {
    NONE(0, 0),

    /** A 1.1 m parapet, which does not hide the train. */
    LOW_PARAPET_110CM(30, 15),

    /** A 2.4 m absorbing wall. */
    ABSORPTIVE_WALL_240CM(80, 40),

    /** A 3.6 m wall leaning over the track. */
    SEMI_ENCLOSED_HOOD_360CM(110, 110),

    /** A tube round the track. */
    FULL_ACOUSTIC_TUBE(150, 150),
    ;

    /** The tenths of a decibel it takes off; the upper floors of a high-rise look over the two lower walls. */
    fun insertionLoss(highRise: Boolean = false): Int = if (highRise) highRiseLoss else loss
}

/** The bands noise maps are drawn in (iOS `NoiseBand`), by the level each begins at, in tenths of a decibel. */
internal enum class RailNoiseBand(val from: Int) {
    BELOW_55(Int.MIN_VALUE),
    FROM_55(550),
    FROM_60(600),
    FROM_65(650),
    FROM_70(700),
    FROM_75(750),
    ;

    companion object {
        fun of(decibels: Int): RailNoiseBand = entries.last { it.from <= decibels }
    }
}

/** The trains of one kind that pass a place in a day (iOS `RailNoise.Source`). */
internal data class RailNoiseSource(
    val traction: RailNoiseTraction,
    val isFreight: Boolean = false,
    /** Whether they are planned faster than [RailNoiseRules.FAST_SPEED] where the track lets them. */
    val isFast: Boolean = false,
    /** Thousandths of trains a day by day (06:00 to 22:00) and by night. */
    val dayTrains: Long,
    val nightTrains: Long,
) {
    /**
     * How loud they are 25 m away on the ground, or `null` without a train;
     * [slowed] where the track keeps them to [RailNoiseRules.FAST_SPEED] or less.
     */
    fun level(slowed: Boolean = false): Int? {
        val trains = Math.addExact(dayTrains, Math.multiplyExact(RailNoiseRules.NIGHT_WEIGHT, nightTrains))
        if (trains <= 0L) return null
        return traction.l25 + (if (isFreight) RailNoiseRules.FREIGHT_TERM else 0) +
            (if (isFast && !slowed) RailNoiseRules.FAST_TERM else 0) + RailNoiseEngine.tenLog(trains, RailNoiseRules.REFERENCE_TRAINS)
    }
}

/** The trains that pass over an edge in a day: by traction, then passengers before freight, then slower first. */
internal data class RailNoiseEdgeTraffic(val edge: Long, val sources: List<RailNoiseSource>)

// endregion

// region What the caller gives

/** A train as its noise counts it: what moves it, and its top speed in km/h. */
internal data class RailNoiseTrain(val id: Long, val traction: RailNoiseTraction, val topSpeed: Long)

/** The trains a level of service needs and how many minutes apart they leave (iOS `ServicePlan`). */
internal data class RailNoisePlan(val trains: Long, val headway: Long)

/** A line's round trip or lap (iOS `LineJourney`): where it starts and the way of each leg. */
internal data class RailNoiseJourney(
    val start: EmptyRunPlatPosition,
    val legs: List<EmptyRunPlatPath>,
    val roundTripMinutes: Long,
    val isRing: Boolean = false,
    /** The legs before which it turns round between its ends. */
    val intermediateTurnbacks: Set<Int> = emptySet(),
)

/** The trains one of a line's services, or one way round its ring, sends out at a headway (iOS `DispatchStream`). */
internal data class RailNoiseStream(
    val trains: List<Long>,
    val journey: RailNoiseJourney?,
    /** The plan of its service at each level it has one at. */
    val plans: Map<ServiceLevelKind, RailNoisePlan>,
)

/** A line as its trains' noise reads it (iOS `ServiceLine`). */
internal data class RailNoiseLine(
    val line: EmptyRunPlatLine,
    /** The speed it plans its journeys at, in km/h. */
    val topSpeed: Long,
    val isFreight: Boolean = false,
    /** A line at a headway: its level at each minute of the day, `CLOSED` outside its window. */
    val levelAt: (Int) -> ServiceLevelKind = { ServiceLevelKind.CLOSED },
    val streams: List<RailNoiseStream> = emptyList(),
)

/** The way of a train of no length from one of a line's calls to the next (iOS `linePath(_:from:to:start:length:routes:lane:memo:)`). */
internal fun interface RailNoisePaths {
    fun path(line: EmptyRunPlatLine, from: Int, to: Int, start: EmptyRunPlatPosition, lane: EmptyRunPlatLane?): EmptyRunPlatPath?
}

/** The part of a world [RailNoiseEngine.railTraffic] reads. */
internal data class RailNoiseService(
    val network: EmptyRunPlatNetwork,
    val lines: List<RailNoiseLine>,
    val trains: List<RailNoiseTrain>,
    val isTrafficControlEnabled: Boolean = false,
    val paths: RailNoisePaths = RailNoisePaths { _, _, _, _, _ -> null },
)

/** A station, as a town's share of diesel trains sees it. */
internal data class RailNoiseStation(val id: Long, val point: CatalogPlanPoint, val isDepot: Boolean = false)

/** The part of a world the noise on its cells comes from. */
internal data class RailNoiseWorld(
    val bounds: CatalogWorldBounds,
    val network: TrackClearanceNetwork,
    /** Whether curves limit speeds, and each edge's limits from its `from` node (iOS `TrackEdge.speedLimits`). */
    val curveSpeedLimits: Boolean = false,
    val speedLimits: Map<Long, List<TrackSpeedLimit>> = emptyMap(),
    val land: CityLand = CityLand(),
    val terrain: LandBlockTerrain = LandBlockTerrain(),
    val buildings: CityBuildings = CityBuildings.EMPTY,
    val placed: List<PlacedBldg> = emptyList(),
)

// endregion

// region The grid

/** A side of an edge, looking from its `from` node to its `to` node. */
internal enum class RailNoiseSide { LEFT, RIGHT }

/** Where a noise barrier may stand: beside one of an edge's pricing lengths, counted from 0 at its `from` node. */
internal data class RailNoiseBarrierSite(val edge: Long, val length: Int, val side: RailNoiseSide)

/** How loud the trains are on one cell, in tenths of a game decibel, at least 1. */
internal data class RailNoiseCell(val position: LandBlockPosition, val decibels: Int) {
    val band: RailNoiseBand get() = RailNoiseBand.of(decibels)
}

/** How loud the trains are on every cell that hears them, by row and then column. */
internal data class RailNoiseGrid(val cells: List<RailNoiseCell>) {
    /** The level on the cell at [row], [column]; 0 where no train is heard. */
    fun decibels(row: Long, column: Long): Int {
        val index = cells.binarySearchBy(LandBlockPosition(row, column)) { it.position }
        return if (index >= 0) cells[index].decibels else 0
    }
}

/** How many of the trains near a station burn fuel, in thousandths; 0 without a train. */
internal data class RailNoiseDieselShare(val station: Long, val permille: Long)

/** A stretch of an edge carried alike (iOS `TrackSectionSpan`). */
internal data class RailNoiseSpan(val kind: TrackClearanceSectionKind, val start: Long, val end: Long)

// endregion

/** The rules of railway noise (iOS `RailNoise`). */
internal object RailNoiseRules {
    /** The highest level the table holds, 120.0 dB, and the highest one edge adds to a cell, 100.0 dB. */
    const val HIGHEST_LEVEL: Int = 1_200
    const val HIGHEST_EDGE_LEVEL: Int = 1_000

    /** The trains a day [RailNoiseTraction.l25] is for, in thousandths. */
    const val REFERENCE_TRAINS: Long = 100_000L

    /** How many trains by day one by night counts as. */
    const val NIGHT_WEIGHT: Long = 3L

    /** The day's minutes, 06:00 to 22:00; the rest is night. */
    val DAY_MINUTES: IntRange = 360 until 1_320
    const val FREIGHT_TERM: Int = 30
    const val FAST_TERM: Int = 30

    /** Trains planned faster than this, in km/h, are louder. */
    const val FAST_SPEED: Long = 250L

    /** Where levels are measured from, 25 m, and the nearest a cell is ever counted, 12.5 m. */
    const val REFERENCE_DISTANCE: Long = 1_600L
    const val NEAREST_DISTANCE: Long = 800L

    /** How far noise is worked out, 512 m, and how far a viaduct or bridge is louder than the ground, 100 m. */
    const val REACH: Long = 32_768L
    const val DECK_REACH: Long = 6_400L

    /**
     * The energy of each level from 0 to [HIGHEST_LEVEL]: each is the one before
     * x 1.023293, rounded down, multiplied in two parts so it never overflows.
     */
    val ENERGY: LongArray = LongArray(HIGHEST_LEVEL + 1).also { table ->
        var value = 1_000_000L
        for (level in table.indices) {
            table[level] = value
            value = value / 1_000_000L * 1_023_293L + value % 1_000_000L * 1_023_293L / 1_000_000L
        }
    }
}

/** What `RailNoise.swift` works out, on values. */
internal object RailNoiseEngine {
    // region Energies

    /** The level whose energy is [energy], rounded down: 0 below the table, the highest above it. */
    fun decibels(energy: Long): Int {
        // The first level of more energy.
        var low = 0
        var high = RailNoiseRules.ENERGY.size
        while (low < high) {
            val middle = (low + high) / 2
            if (RailNoiseRules.ENERGY[middle] <= energy) low = middle + 1 else high = middle
        }
        return maxOf(0, low - 1)
    }

    /** 10 log10([numerator] / [denominator]) in tenths, rounded toward 0; both must be positive, and beyond 120 dB it stays there. */
    fun tenLog(numerator: Long, denominator: Long): Int {
        require(numerator > 0L && denominator > 0L) { "a level needs two positive amounts" }
        if (numerator < denominator) return -tenLog(denominator, numerator)
        val energy = if (numerator <= Long.MAX_VALUE / 1_000_000L) {
            numerator * 1_000_000L / denominator
        } else {
            val exact = BigInteger.valueOf(numerator).multiply(BigInteger.valueOf(1_000_000L)).divide(BigInteger.valueOf(denominator))
            if (exact.bitLength() > 63) Long.MAX_VALUE else exact.toLong()
        }
        return decibels(energy)
    }

    /** Two energies together, at most `Long.MAX_VALUE`. */
    fun sum(a: Long, b: Long): Long = if (b > 0L && a > Long.MAX_VALUE - b) Long.MAX_VALUE else a + b

    /** How loud [sources] are together 25 m away, or `null` without a train. */
    fun level(sources: List<RailNoiseSource>, slowed: Boolean): Int? {
        val levels = sources.mapNotNull { it.level(slowed) }
        if (levels.isEmpty()) return null
        return decibels(levels.fold(0L) { total, level -> sum(total, RailNoiseRules.ENERGY[level.coerceIn(0, RailNoiseRules.HIGHEST_EDGE_LEVEL)]) })
    }

    // endregion

    // region The way to the listener

    /** What carries the track adds, [distance] away; `null` for a tunnel, which is heard at its portals alone. */
    fun structureTerm(kind: TrackClearanceSectionKind, isPortal: Boolean, distance: Long): Int? = when (kind) {
        TrackClearanceSectionKind.SURFACE, TrackClearanceSectionKind.EMBANKMENT -> 0
        TrackClearanceSectionKind.CUTTING -> -50
        TrackClearanceSectionKind.VIADUCT, TrackClearanceSectionKind.BRIDGE -> if (distance <= RailNoiseRules.DECK_REACH) 30 else 0
        TrackClearanceSectionKind.TUNNEL -> if (isPortal) 30 else null
    }

    /** The tenths of a decibel lost over [distance] from 25 m: negative, so louder, nearer than that. */
    fun distanceLoss(distance: Long, soft: Boolean): Int =
        (if (soft) 15 else 10) * tenLog(maxOf(RailNoiseRules.NEAREST_DISTANCE, distance), RailNoiseRules.REFERENCE_DISTANCE) / 10

    /** How loud track whose trains are [emission] 25 m away is [distance] away: 0 where it is not heard. */
    fun receivedLevel(
        emission: Int,
        distance: Long,
        kind: TrackClearanceSectionKind = TrackClearanceSectionKind.SURFACE,
        isPortal: Boolean = false,
        soft: Boolean = false,
        barrier: RailNoiseBarrierRank = RailNoiseBarrierRank.NONE,
        highRise: Boolean = false,
    ): Int {
        if (distance > RailNoiseRules.REACH) return 0
        val structure = structureTerm(kind, isPortal, distance) ?: return 0
        val level = emission + structure - barrier.insertionLoss(highRise) - distanceLoss(distance, soft)
        return level.coerceIn(0, RailNoiseRules.HIGHEST_EDGE_LEVEL)
    }

    // endregion

    // region The trains on each edge

    /** A kind of train, as [Tally] counts it. */
    private data class Kind(val traction: RailNoiseTraction, val isFreight: Boolean, val isFast: Boolean) {
        val rank: Int get() = traction.ordinal * 4 + (if (isFreight) 2 else 0) + (if (isFast) 1 else 0)
    }

    private class Count(var day: Long = 0L, var night: Long = 0L)

    /** The trains counted on each edge, by kind. */
    private class Tally {
        val trains = HashMap<Long, HashMap<Kind, Count>>()

        /** Counts [day] and [night] thousandths of trains, shared among [fleet] by its numbers, on each of [edges] each time it is listed. */
        fun add(day: Long, night: Long, fleet: Map<Kind, Long>, edges: List<Long>) {
            val total = fleet.values.sum()
            if (total <= 0L || day + night <= 0L) return
            for (edge in edges) {
                val kinds = trains.getOrPut(edge) { HashMap() }
                for ((kind, number) in fleet) {
                    val count = kinds.getOrPut(kind) { Count() }
                    count.day = Math.addExact(count.day, Math.multiplyExact(day, number) / total)
                    count.night = Math.addExact(count.night, Math.multiplyExact(night, number) / total)
                }
            }
        }
    }

    /**
     * The trains the lines send over each edge on an average day, by ascending
     * edge; edges with none are left out. A line at a headway sends a train every
     * headway of each level its window is open at, as far apart as the trains it
     * has need; a line with runs sends each run on its days of the week, by day or
     * by night as each leg leaves. Trains of several kinds share a line's trains a
     * day by their number.
     */
    fun railTraffic(service: RailNoiseService): List<RailNoiseEdgeTraffic> {
        val tally = Tally()
        val trains = HashMap<Long, RailNoiseTrain>()
        for (train in service.trains) trains.putIfAbsent(train.id, train)
        for (line in service.lines) {
            fun fleet(ids: List<Long>): Map<Kind, Long> = ids.mapNotNull { trains[it] }.groupingBy { train ->
                Kind(train.traction, line.isFreight, minOf(line.topSpeed, train.topSpeed) > RailNoiseRules.FAST_SPEED)
            }.fold(0L) { count, _ -> count + 1L }
            if (line.line.hasRuns) {
                tallyRuns(service, line.line, fleet(line.line.trains), tally)
            } else {
                for (stream in line.streams) tallyHeadways(service, line, stream, fleet(stream.trains), tally)
            }
        }
        return service.network.track.edges.mapNotNull { edge ->
            tally.trains[edge.id]?.let { kinds ->
                RailNoiseEdgeTraffic(
                    edge.id,
                    kinds.entries.sortedBy { it.key.rank }.map { (kind, count) ->
                        RailNoiseSource(kind.traction, kind.isFreight, kind.isFast, count.day, count.night)
                    },
                )
            }
        }
    }

    /** Adds the trains one of [line]'s streams sends out at its headways to [tally]. */
    private fun tallyHeadways(service: RailNoiseService, line: RailNoiseLine, stream: RailNoiseStream, fleet: Map<Kind, Long>, tally: Tally) {
        val driven = stream.journey ?: return
        if (stream.trains.isEmpty()) return
        // The minutes of the day the line is open at each level.
        val open = HashMap<ServiceLevelKind, Count>()
        for (minute in 0 until MINUTES_PER_DAY) {
            val level = line.levelAt(minute)
            if (level == ServiceLevelKind.CLOSED) continue
            val minutes = open.getOrPut(level) { Count() }
            if (minute in RailNoiseRules.DAY_MINUTES) minutes.day += 1L else minutes.night += 1L
        }
        var day = 0L
        var night = 0L
        for ((level, minutes) in open) {
            val plan = stream.plans[level] ?: continue
            // A plan's trains are both ways' on a ring.
            val running = minOf(stream.trains.size.toLong(), if (line.line.isRing) plan.trains / 2L else plan.trains)
            if (running <= 0L) continue
            val shared = driven.roundTripMinutes / running + if (driven.roundTripMinutes % running == 0L) 0L else 1L
            val headway = maxOf(plan.headway, shared)
            day += minutes.day * 1_000L / headway
            night += minutes.night * 1_000L / headway
        }
        val legs = edgesPassed(service.network, driven.start, driven.legs, isLap = driven.isRing) { leg ->
            (!driven.isRing && leg == driven.legs.size / 2) || leg in driven.intermediateTurnbacks
        }
        tally.add(day, night, fleet, legs.flatten())
    }

    /** Adds the runs [line] sends out to [tally]. */
    private fun tallyRuns(service: RailNoiseService, line: EmptyRunPlatLine, fleet: Map<Kind, Long>, tally: Tally) {
        if (fleet.isEmpty()) return
        // The trains a week over each leg of each way, counted before they are
        // made a day's and shared, so that is rounded once.
        val weeks = LinkedHashMap<Pair<List<Int>, EmptyRunPlatLane?>, List<Count>>()
        for (run in line.runs) {
            if (!line.sends(run)) continue
            val calls = line.callsOf(run)
            val legs = weeks.getOrPut(calls to run.lane) { List(maxOf(0, calls.size - 1)) { Count() } }
            val days = Integer.bitCount(run.days).toLong()
            for ((leg, time) in legs.zip(run.times)) {
                val minute = time.departure / GameTime.SECONDS_PER_MINUTE % MINUTES_PER_DAY
                if (minute.toInt() in RailNoiseRules.DAY_MINUTES) leg.day += days else leg.night += days
            }
        }
        for ((way, legs) in weeks) {
            for ((leg, edges) in legs.zip(edgesPassed(service, line, way.first, way.second))) {
                tally.add(leg.day * 1_000L / 7L, leg.night * 1_000L / 7L, fleet, edges)
            }
        }
    }

    /**
     * The edges a train of no length passes on each leg of [line] calling at
     * [calls] one way in [lane]: from the berth of the first call with the
     * shortest way, the first among equals, turning round between its calls only
     * where the track makes it. None when no berth has a way.
     */
    private fun edgesPassed(service: RailNoiseService, line: EmptyRunPlatLine, calls: List<Int>, lane: EmptyRunPlatLane?): List<List<Long>> {
        var least = 0L
        var best: List<List<Long>>? = null
        for (berth in service.network.berths(line.stops[calls[0]], length = 0L)) {
            val start = EmptyRunPlatPosition(berth.traversal, berth.offset)
            var placement = EmptyRunPlatPlacement(start, emptyList(), length = 0L)
            val driven = ArrayList<EmptyRunPlatPath>()
            val turnbacks = HashSet<Int>()
            for (leg in 1 until calls.size) {
                var path = service.paths.path(line, calls[leg - 1], calls[leg], placement.position, lane)
                if (path == null && service.isTrafficControlEnabled && driven.isNotEmpty()) {
                    placement = service.network.turnedRound(placement)
                    path = service.paths.path(line, calls[leg - 1], calls[leg], placement.position, lane)
                    turnbacks.add(driven.size)
                }
                if (path == null) break
                driven.add(path)
                placement = service.network.placementAfter(placement, path)
            }
            if (driven.size != calls.size - 1) continue
            val distance = driven.fold(0L) { sum, path -> Math.addExact(sum, path.distance) }
            if (best == null || distance < least) {
                least = distance
                best = edgesPassed(service.network, start, driven, isLap = false) { it in turnbacks }
            }
        }
        return best ?: emptyList()
    }

    /**
     * The edges a train passes on each of [paths], driven one after the other from
     * [start], turning round before those [turnsBefore] names. A path lists the
     * edges it enters, not the one it sets off on: that one counts where the pass
     * over it begins, at the start (but on a lap, which comes back to it) and
     * where the train turns round.
     */
    fun edgesPassed(
        network: EmptyRunPlatNetwork,
        start: EmptyRunPlatPosition,
        paths: List<EmptyRunPlatPath>,
        isLap: Boolean,
        turnsBefore: (Int) -> Boolean,
    ): List<List<Long>> {
        var current = start.traversal.edge
        val leavesFirst = !isLap && start.offset < (network.edge(current)?.length ?: 0L)
        return paths.mapIndexed { index, path ->
            val entered = path.traversals.map { it.edge }
            val edges = if (path.distance > 0L && ((index == 0 && leavesFirst) || turnsBefore(index))) listOf(current) + entered else entered
            current = entered.lastOrNull() ?: current
            edges
        }
    }

    // endregion

    // region Queries

    /**
     * How loud [traffic] is on each cell within [RailNoiseRules.REACH] of its
     * track. The ground is soft where there is a farm, a park or nothing, and hard
     * on every other cell and over water; a cell with a D4 city building is a
     * high-rise. [barrier] says which wall stands beside a length of track, on the
     * side the cell lies.
     */
    fun railNoiseGrid(
        world: RailNoiseWorld,
        traffic: List<RailNoiseEdgeTraffic>,
        barrier: (RailNoiseBarrierSite) -> RailNoiseBarrierRank = { RailNoiseBarrierRank.NONE },
    ): RailNoiseGrid {
        val energies = HashMap<LandBlockPosition, Long>()
        val covered = coveredByCompanyBuildings(world.placed)
        for (one in traffic) {
            val edge = world.network.edge(one.edge) ?: continue
            val geometry = world.network.shape(one.edge)?.geometry ?: continue
            val full = level(one.sources, slowed = false) ?: continue
            val slowed = level(one.sources, slowed = true) ?: continue
            val lengths = lengths(world, edge, geometry.length)
            for ((cell, heard) in nearestLengths(world.bounds, geometry)) {
                val length = lengths[heard.length]
                if (length.kind == TrackClearanceSectionKind.TUNNEL && !length.isPortal) continue
                val level = receivedLevel(
                    emission = if (length.isSlow) slowed else full,
                    distance = heard.distance,
                    kind = length.kind,
                    isPortal = length.isPortal,
                    soft = isSoftGround(world, cell, covered),
                    barrier = barrier(RailNoiseBarrierSite(edge.id, heard.length, heard.side)),
                    highRise = world.buildings.building(cell.row, cell.column)?.density == CityBuildingDensity.D4,
                )
                if (level > 0) energies[cell] = sum(energies[cell] ?: 0L, RailNoiseRules.ENERGY[level])
            }
        }
        return RailNoiseGrid(energies.entries.sortedBy { it.key }.map { (cell, energy) -> RailNoiseCell(cell, decibels(energy)) })
    }

    /** How many of the trains in the catchment of station [id] burn fuel, in thousandths; `null` for one that does not exist. */
    fun townDieselSharePermille(
        network: TrackClearanceNetwork,
        traffic: List<RailNoiseEdgeTraffic>,
        stations: List<RailNoiseStation>,
        id: Long,
    ): Long? = stations.firstOrNull { it.id == id }?.let { dieselShares(network, traffic, listOf(it)).first().permille }

    /** [townDieselSharePermille] of every station but the depots, by ascending station. */
    fun townDieselSharesPermille(
        network: TrackClearanceNetwork,
        traffic: List<RailNoiseEdgeTraffic>,
        stations: List<RailNoiseStation>,
    ): List<RailNoiseDieselShare> = dieselShares(network, traffic, stations.filterNot { it.isDepot }.sortedBy { it.id })

    /** Each train counts by how far it runs inside the catchment, a pricing length by its middle; night and day alike. */
    private fun dieselShares(
        network: TrackClearanceNetwork,
        traffic: List<RailNoiseEdgeTraffic>,
        stations: List<RailNoiseStation>,
    ): List<RailNoiseDieselShare> {
        if (stations.isEmpty()) return emptyList()
        val all = LongArray(stations.size)
        val burning = LongArray(stations.size)
        val reach = CityLand.CATCHMENT_RADIUS
        for (one in traffic) {
            val geometry = network.shape(one.edge)?.geometry ?: continue
            fun count(sources: List<RailNoiseSource>) = sources.fold(0L) { sum, source ->
                Math.addExact(sum, Math.addExact(source.dayTrains, source.nightTrains))
            }
            val trains = count(one.sources)
            val diesel = count(one.sources.filter { it.traction.isDieselOrSteam })
            for (start in 0L until geometry.length step PRICED) {
                val end = minOf(geometry.length, start + PRICED)
                val middle = geometry.position((start + end) / 2L)
                stations.forEachIndexed { index, station ->
                    val dx = Math.abs(middle.x - station.point.x)
                    val dy = Math.abs(middle.y - station.point.y)
                    if (dx < reach && dy < reach && dx * dx + dy * dy < reach * reach) {
                        all[index] = Math.addExact(all[index], Math.multiplyExact(trains, end - start))
                        burning[index] = Math.addExact(burning[index], Math.multiplyExact(diesel, end - start))
                    }
                }
            }
        }
        return stations.mapIndexed { index, station ->
            RailNoiseDieselShare(station.id, if (all[index] > 0L) Math.multiplyExact(burning[index], 1_000L) / all[index] else 0L)
        }
    }

    // endregion

    // region The track and the ground

    /** What one pricing length of an edge is to a listener. */
    private class Length(
        val kind: TrackClearanceSectionKind,
        /** Whether it is the last of a tunnel before daylight. */
        val isPortal: Boolean,
        /** Whether the track keeps trains to [RailNoiseRules.FAST_SPEED] there. */
        val isSlow: Boolean,
    )

    /** The pricing length of an edge nearest to a cell, how far it is, and the side of the track the cell lies on. */
    private class Heard(val length: Int, val distance: Long, val side: RailNoiseSide)

    /** The stretches of [edge], [length] long, carried alike: its sections, or the whole of it (iOS `TrackEdge.sectionSpans`). */
    fun sectionSpans(edge: TrackClearanceEdge, length: Long): List<RailNoiseSpan> {
        if (edge.sections.isEmpty()) {
            val kind = when (edge.structure) {
                TrackClearanceStructure.SURFACE, TrackClearanceStructure.AUTOMATIC -> TrackClearanceSectionKind.SURFACE
                TrackClearanceStructure.ELEVATED -> TrackClearanceSectionKind.VIADUCT
                TrackClearanceStructure.BRIDGE -> TrackClearanceSectionKind.BRIDGE
                TrackClearanceStructure.TUNNEL -> TrackClearanceSectionKind.TUNNEL
            }
            return listOf(RailNoiseSpan(kind, 0L, length))
        }
        var lengths = 0L
        return edge.sections.map { section ->
            val start = lengths * PRICED
            lengths += section.lengths
            RailNoiseSpan(section.kind, start, minOf(length, lengths * PRICED))
        }
    }

    /** Whether a tunnel and track in the open both end at node [id] (iOS `isTunnelPortal(_:)`). */
    fun isTunnelPortal(network: TrackClearanceNetwork, id: Long): Boolean {
        val kinds = network.edgesAt(id).map { edge ->
            val spans = sectionSpans(edge, network.length(edge.id))
            (if (id == edge.from) spans.first() else spans.last()).kind
        }
        return TrackClearanceSectionKind.TUNNEL in kinds && kinds.any { it != TrackClearanceSectionKind.TUNNEL }
    }

    private fun lengths(world: RailNoiseWorld, edge: TrackClearanceEdge, edgeLength: Long): List<Length> {
        val count = pricedLengths(edgeLength)
        val kinds = sectionSpans(edge, edgeLength).flatMap { span -> List(((span.end - span.start + PRICED - 1L) / PRICED).toInt()) { span.kind } }
        fun isTunnel(index: Int) = kinds[minOf(index, kinds.size - 1)] == TrackClearanceSectionKind.TUNNEL
        val limits = if (world.curveSpeedLimits) world.speedLimits[edge.id].orEmpty().filter { it.speed <= RailNoiseRules.FAST_SPEED } else emptyList()
        return List(count) { index ->
            val opensBefore = if (index == 0) isTunnelPortal(world.network, edge.from) else !isTunnel(index - 1)
            val opensAfter = if (index == count - 1) isTunnelPortal(world.network, edge.to) else !isTunnel(index + 1)
            val middle = (index * PRICED + minOf(edgeLength, (index + 1) * PRICED)) / 2L
            Length(
                kind = kinds[minOf(index, kinds.size - 1)],
                isPortal = isTunnel(index) && (opensBefore || opensAfter),
                isSlow = limits.any { it.start <= middle && middle < it.end },
            )
        }
    }

    private fun pricedLengths(length: Long): Int = maxOf(1L, (length + PRICED - 1L) / PRICED).toInt()

    /** The pricing length of [geometry] nearest to each cell of the world within [RailNoiseRules.REACH] of it. */
    private fun nearestLengths(bounds: CatalogWorldBounds, geometry: TrackClearanceGeometry): Map<LandBlockPosition, Heard> {
        val reach = RailNoiseRules.REACH
        val count = pricedLengths(geometry.length)
        val ends = List(count + 1) { geometry.position(minOf(geometry.length, it * PRICED)).plan }
        val rows = LandBlocksEngine.rows(bounds)
        val columns = LandBlocksEngine.columns(bounds)
        val nearest = HashMap<LandBlockPosition, Heard>()
        for (index in 0 until count) {
            val a = ends[index]
            val b = ends[index + 1]
            val along = WorldCoordPlanPoints.vector(b, from = a)
            val squaredLength = along.dot(along)
            val near = maxOf(0L, LandEngine.cellIndex(minOf(a.y, b.y) - reach))..minOf(rows - 1L, LandEngine.cellIndex(maxOf(a.y, b.y) + reach))
            val across = maxOf(0L, LandEngine.cellIndex(minOf(a.x, b.x) - reach))..minOf(columns - 1L, LandEngine.cellIndex(maxOf(a.x, b.x) + reach))
            for (row in near) {
                for (column in across) {
                    val middle = LandEngine.middle(row, column)
                    val fromA = WorldCoordPlanPoints.vector(middle, from = a)
                    val fromB = WorldCoordPlanPoints.vector(middle, from = b)
                    val reached = along.dot(fromA)
                    // Behind this length's start the one before is as near, and
                    // past its end, on the next one's way, that is nearer.
                    if (index > 0 && reached < 0L) continue
                    if (index + 1 < count && reached > squaredLength &&
                        WorldCoordPlanPoints.vector(ends[index + 2], from = b).dot(fromB) > 0L
                    ) {
                        continue
                    }
                    val cross = along.cross(fromA)
                    val squared = when {
                        reached <= 0L -> fromA.dot(fromA)
                        reached >= squaredLength -> fromB.dot(fromB)
                        else -> Math.multiplyExact(cross, cross) / squaredLength
                    }
                    if (squared > reach * reach) continue
                    val distance = TrackClearanceFixedPoint.squareRoot(squared)
                    val cell = LandBlockPosition(row, column)
                    val known = nearest[cell]
                    if (known != null && known.distance <= distance) continue
                    // The world's y grows southward, so a positive cross product is to the right.
                    nearest[cell] = Heard(index, distance, if (cross < 0L) RailNoiseSide.LEFT else RailNoiseSide.RIGHT)
                }
            }
        }
        return nearest
    }

    /** The cells a building of the company stands on part of, but for its parks and farms. */
    private fun coveredByCompanyBuildings(placed: List<PlacedBldg>): Set<LandBlockPosition> {
        val cells = HashSet<LandBlockPosition>()
        for (building in placed) {
            if (building.kind.use == CityLandUse.PARK || building.kind.use == CityLandUse.AGRICULTURAL) continue
            for (row in building.rows) for (column in building.columns) cells.add(LandBlockPosition(row, column))
        }
        return cells
    }

    private fun isSoftGround(world: RailNoiseWorld, cell: LandBlockPosition, covered: Set<LandBlockPosition>): Boolean {
        if (cell in covered || world.terrain.isWater(cell.row, cell.column)) return false
        val use = world.land.cell(cell.row, cell.column)?.use ?: return true
        return use == LandBlockUse.PARK || use == LandBlockUse.AGRICULTURAL
    }

    // endregion

    private const val PRICED: Long = TrackClearanceEngine.TRACK_PRICING_LENGTH
    private const val MINUTES_PER_DAY: Int = 1_440
}

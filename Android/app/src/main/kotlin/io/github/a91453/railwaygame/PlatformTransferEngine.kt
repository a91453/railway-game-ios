package io.github.a91453.railwaygame

/*
 * Decision 2157 (iOS decisions 912, 740 and 1304): a change of line within one
 * station costs what the two lines' platforms make it cost: across one island
 * platform, a walk to another platform on the same level, or a climb to another
 * level. A 1:1 port of GameCore's `Passenger/PlatformTransfer.swift`, with the
 * constants and tiers of `PassengerRoutes.swift` it is written in.
 *
 * Derived from the track, the platforms and the lines' preferences, over plain
 * values in whole numbers; nothing here is saved. The track is a
 * [TrackClearanceNetwork]. GameCore stays the one authority, and nothing in the
 * app reads this yet. Change iOS first: the tests read the Swift source.
 */

/** How a change between two platforms of one station is made (iOS `PlatformChangeKind`). */
internal enum class PlatTransferKind(val rawValue: String) {
    /** Across one island platform, or on the same platform. */
    ACROSS_PLATFORM("acrossPlatform"),

    /** To another platform on the same level, over a footbridge or through an underpass. */
    SAME_LEVEL("sameLevel"),

    /** To a platform on another level. */
    OTHER_LEVEL("otherLevel"),

    /** One of the two lines does not name its platform. */
    UNSPECIFIED("unspecified"),
}

/** A change of trains' transfer type by distance (iOS `PassengerTransferTier`). */
internal enum class PlatTransferTier(val rawValue: String, private val factorTenths: Long) {
    OVERLAP("overlap", 8L),
    SAME_PLATFORM("samePlatform", 8L),
    PASSAGE("passage", 12L),
    VIRTUAL("virtual", 17L),
    ;

    /** The tier's transfer penalty, a perceived cost of route choice only. */
    val penaltySeconds: Long get() = PlatTransferRules.BASE_SECONDS * factorTenths / 10L

    companion object {
        /** The walk across [squaredDistance] world units² at 5 km/h, in whole seconds rounded up. */
        fun walkSeconds(squaredDistance: Long): Long {
            var units = TrackClearanceFixedPoint.squareRoot(squaredDistance)
            if (units * units < squaredDistance) units += 1L
            val perHour = PlatTransferRules.WALKING_METRES_PER_HOUR * PlatTransferRules.UNITS_PER_METRE
            return (units * GameTime.SECONDS_PER_HOUR + perHour - 1L) / perHour
        }
    }
}

/** The constants of decision 912 (iOS `PlatformTransferRules`), and those of iOS `PassengerTransferRules` they stand on. */
internal object PlatTransferRules {
    /** The least change across one island platform. */
    const val ACROSS_PLATFORM_SECONDS: Long = 60L

    /** Platforms whose middles stand this far apart in height or more are on different levels. */
    const val LEVEL_METRES: Long = 4L

    /** The climb for each [LEVEL_METRES] step, or part of one. */
    const val CLIMB_SECONDS_PER_STEP: Long = 30L

    /** How far apart an island's two tracks stand. */
    const val ISLAND_MINIMUM_CENTIMETRES: Long = 520L
    const val ISLAND_MAXIMUM_METRES: Long = 15L

    /** Tracks farther than this above or below do not stand between two platforms. */
    const val BESIDE_HEIGHT_METRES: Long = 3L

    /** The transfer base the tier factors multiply (iOS `PassengerTransferRules.baseSeconds`). */
    const val BASE_SECONDS: Long = 900L
    const val WALKING_METRES_PER_HOUR: Long = 5_000L

    /** The least time between getting off one train and boarding another line's. */
    const val MINIMUM_CHANGE_SECONDS: Long = 120L

    /** World units in a metre (iOS `WorldCoordinate.unitsPerMetre`). */
    const val UNITS_PER_METRE: Long = 64L
}

/** A change between two platforms of one station (iOS `PlatformChange`). */
internal data class PlatTransferChange(
    val kind: PlatTransferKind,
    /** The walk between the platforms' middles; 0 across a platform. */
    val walkSeconds: Long = 0L,
    /** The stairs or escalators between levels; 0 on one level. */
    val climbSeconds: Long = 0L,
) {
    /** The perceived cost in route choice. */
    val penaltySeconds: Long
        get() = when (kind) {
            PlatTransferKind.ACROSS_PLATFORM, PlatTransferKind.UNSPECIFIED -> PlatTransferTier.SAME_PLATFORM.penaltySeconds
            PlatTransferKind.SAME_LEVEL, PlatTransferKind.OTHER_LEVEL ->
                Math.addExact(Math.addExact(PlatTransferTier.PASSAGE.penaltySeconds, walkSeconds), climbSeconds)
        }

    /** The least time between getting off and boarding. */
    val minimumSeconds: Long
        get() = when (kind) {
            PlatTransferKind.ACROSS_PLATFORM -> PlatTransferRules.ACROSS_PLATFORM_SECONDS
            PlatTransferKind.UNSPECIFIED -> PlatTransferRules.MINIMUM_CHANGE_SECONDS
            PlatTransferKind.SAME_LEVEL, PlatTransferKind.OTHER_LEVEL ->
                maxOf(PlatTransferRules.MINIMUM_CHANGE_SECONDS, Math.addExact(walkSeconds, climbSeconds))
        }

    companion object {
        /** The change between lines that do not both name their platform. */
        val UNKNOWN = PlatTransferChange(PlatTransferKind.UNSPECIFIED)
    }
}

/** A station's platform along a stretch of an edge (iOS `TrackPlatform`). */
internal data class PlatTransferPlatform(val station: Long, val edge: Long, val start: Long, val end: Long)

/** Which runs a preference is for (iOS `RunLane`). */
internal enum class PlatTransferLane { LOCAL, EXPRESS }

/** The platform a line names for one leg of a service (iOS `LineRoutePreference`, without its way there). */
internal data class PlatTransferPreference(
    /** Indices in the line's stops. */
    val from: Int,
    val to: Int,
    val platform: PlatTransferPlatform,
    /** The platforms to try after [platform]; with any, the train is free among them. */
    val alternates: List<PlatTransferPlatform> = emptyList(),
    /** `null` for the leg's runs of no lane. */
    val lane: PlatTransferLane? = null,
)

/** A further service of a line: the stops it calls at, by index (iOS `LinePattern`). */
internal data class PlatTransferPattern(val calls: List<Int>, val preferences: List<PlatTransferPreference> = emptyList())

/** A line as a change of trains sees it (iOS `ServiceLine`). */
internal data class PlatTransferLine(
    val id: Long,
    val stops: List<Long>,
    val preferences: List<PlatTransferPreference> = emptyList(),
    val patterns: List<PlatTransferPattern> = emptyList(),
    val isRing: Boolean = false,
    val isFreight: Boolean = false,
) {
    /** The line's own service, 0, and one for each pattern. */
    val serviceCount: Int get() = 1 + patterns.size

    /** The service [pattern] names, or `null` when the line has no such pattern. */
    fun service(pattern: Long?): Int? = when (pattern) {
        null -> 0
        in patterns.indices -> pattern.toInt() + 1
        else -> null
    }

    /** The stops service [service] calls at, by index. */
    fun calls(service: Int): List<Int> = if (service == 0) stops.indices.toList() else patterns[service - 1].calls

    fun preferences(service: Int): List<PlatTransferPreference> = if (service == 0) preferences else patterns[service - 1].preferences

    /** The first stops a passenger is taken to call at: a ring's every stop, else the service's. */
    fun stopsCalledAt(service: Int): List<Int> = if (isRing) stops.indices.toList() else calls(service)

    /** The stops in the order a train going [direction] calls at them; a ring's lap ends where it began. */
    fun order(service: Int, direction: PaxJourneyDirection): List<Int> {
        val outbound = direction == PaxJourneyDirection.OUTBOUND
        if (!isRing) return calls(service).let { if (outbound) it else it.reversed() }
        val lap = stops.indices.toList() + 0
        return if (outbound) lap else lap.reversed()
    }
}

/** One way a line's trains call at a station, and the platform they stand at when the line names it (iOS `LinePlatformCall`). */
internal data class PlatTransferCall(
    val line: Long,
    /** `null` for the line's own service; otherwise its pattern's index. */
    val pattern: Long?,
    val direction: PaxJourneyDirection,
    val platform: PlatTransferPlatform?,
)

/** The part of a world [PlatformTransferEngine] reads. */
internal class PlatTransferWorld(
    val network: TrackClearanceNetwork,
    val lines: List<PlatTransferLine> = emptyList(),
    val climbSaving: PlatTransferClimbSaving = PlatTransferClimbSaving.NONE,
)

/**
 * The seconds a station's escalators save on the steps of 4 m between two of
 * its platforms at these heights (iOS `undergroundClimbSaving(from:at:to:at:steps:)`,
 * decision 1854). It reads the ground, so the caller gives it.
 */
internal fun interface PlatTransferClimbSaving {
    fun seconds(a: PlatTransferPlatform, heightA: Long, b: PlatTransferPlatform, heightB: Long, steps: Long): Long

    companion object {
        /** Of a world without links between storeys. */
        val NONE = PlatTransferClimbSaving { _, _, _, _, _ -> 0L }
    }
}

/** The changes worked out so far, by the leg ridden and the next (iOS `DispatchMemo.platformChanges`). */
internal class PlatTransferMemo {
    private val changes = HashMap<Pair<PaxJourneyLeg, PaxJourneyLeg>, PlatTransferChange>()

    /** [PlatformTransferEngine.change] of two legs, worked out once. */
    fun change(world: PlatTransferWorld, arriving: PaxJourneyLeg, departing: PaxJourneyLeg): PlatTransferChange =
        changes.getOrPut(arriving to departing) { PlatformTransferEngine.change(world, arriving, departing) }
}

/** What `PlatformTransfer.swift` adds to `GameWorld`, on values. */
internal object PlatformTransferEngine {
    // region The change between two platforms

    /**
     * The change between platforms [a] and [b] of one station; `null` when
     * either is not on the track or they are of different stations.
     */
    fun change(
        network: TrackClearanceNetwork,
        a: PlatTransferPlatform,
        b: PlatTransferPlatform,
        climbSaving: PlatTransferClimbSaving = PlatTransferClimbSaving.NONE,
    ): PlatTransferChange? {
        if (a.station != b.station) return null
        val geometryA = network.shape(a.edge)?.geometry ?: return null
        val geometryB = network.shape(b.edge)?.geometry ?: return null
        if (a.end > geometryA.length || b.end > geometryB.length) return null
        if (a == b) return PlatTransferChange(PlatTransferKind.ACROSS_PLATFORM)
        val middleA = geometryA.position((a.start + a.end) / 2L)
        val middleB = geometryB.position((b.start + b.end) / 2L)
        val rise = Math.abs(middleA.z - middleB.z)
        val walk = PlatTransferTier.walkSeconds(squaredDistance(middleA.plan, middleB.plan))
        val step = PlatTransferRules.LEVEL_METRES * PlatTransferRules.UNITS_PER_METRE
        if (rise >= step) {
            val steps = (rise + step - 1L) / step
            // Decision 1854: the station's escalators save some of it.
            val saved = climbSaving.seconds(a, middleA.z, b, middleB.z, steps)
            return PlatTransferChange(PlatTransferKind.OTHER_LEVEL, walk, steps * PlatTransferRules.CLIMB_SECONDS_PER_STEP - saved)
        }
        if (a.edge != b.edge && isIsland(network, a, geometryA, middleA, b, geometryB, middleB)) {
            return PlatTransferChange(PlatTransferKind.ACROSS_PLATFORM)
        }
        return PlatTransferChange(PlatTransferKind.SAME_LEVEL, walk)
    }

    /**
     * Whether [a] and [b] are the two sides of one island platform: their
     * tracks run side by side (within 20°), one's middle is 5.2 to 15 m across
     * from the other's track, and no other track on their level crosses the way
     * between.
     */
    private fun isIsland(
        network: TrackClearanceNetwork,
        a: PlatTransferPlatform, geometryA: TrackClearanceGeometry, middleA: TrackClearancePoint,
        b: PlatTransferPlatform, geometryB: TrackClearanceGeometry, middleB: TrackClearancePoint,
    ): Boolean {
        val lineA = geometryA.stretch(a.start, a.end).points
        val lineB = geometryB.stretch(b.start, b.end).points
        val wayA = TrackClearanceVector.between(lineA.first(), lineA.last())
        val wayB = TrackClearanceVector.between(lineB.first(), lineB.last())
        if (!isParallel(wayA, wayB)) return false
        // Across: the middle of one stands beside the other's stretch, not beyond its ends.
        val footOnB = foot(middleA.plan, lineB)
        val from = if (footOnB != null) middleA.plan else foot(middleB.plan, lineA) ?: return false
        val to = footOnB ?: middleB.plan
        val unit = PlatTransferRules.UNITS_PER_METRE
        val gap = squaredDistance(from, to)
        val least = PlatTransferRules.ISLAND_MINIMUM_CENTIMETRES * unit / 100L
        val most = PlatTransferRules.ISLAND_MAXIMUM_METRES * unit
        if (gap < least * least || gap > most * most) return false
        // No other track on this level crosses the way across. An edge lies
        // within the box of its ends and control points: skip those whose box
        // misses the way's, a metre wider each side.
        val height = (middleA.z + middleB.z) / 2L
        val minimum = CatalogPlanPoint(minOf(from.x, to.x) - unit, minOf(from.y, to.y) - unit)
        val maximum = CatalogPlanPoint(maxOf(from.x, to.x) + unit, maxOf(from.y, to.y) + unit)
        return network.edges.none { edge ->
            val shape = network.shape(edge.id)
            edge.id != a.edge && edge.id != b.edge && shape != null &&
                TrackClearanceEngine.boxesMeet(minimum, maximum, shape.box.minimum, shape.box.maximum) &&
                crosses(shape.geometry, from, to, height)
        }
    }

    /** Whether the track of [geometry] crosses the way from [from] to [to] within 3 m of [height]. */
    private fun crosses(geometry: TrackClearanceGeometry, from: CatalogPlanPoint, to: CatalogPlanPoint, height: Long): Boolean {
        val points = geometry.points
        return (0..<points.lastIndex).any { index ->
            cross(from, to, points[index], points[index + 1]) && run {
                val middle = (geometry.height(geometry.distances[index]) + geometry.height(geometry.distances[index + 1])) / 2L
                Math.abs(middle - height) <= PlatTransferRules.BESIDE_HEIGHT_METRES * PlatTransferRules.UNITS_PER_METRE
            }
        }
    }

    /** Whether two directions are within about 20° of each other, either way round (cos² ≥ 0.88). */
    private fun isParallel(u: TrackClearanceVector, v: TrackClearanceVector): Boolean {
        val a = small(u)
        val b = small(v)
        val dot = a.dot(b)
        val lengths = a.dot(a) * b.dot(b)
        return lengths > 0L && 100L * dot * dot >= 88L * lengths
    }

    /** [vector] halved until its products fit. */
    private fun small(vector: TrackClearanceVector): TrackClearanceVector {
        var x = vector.dx
        var y = vector.dy
        while (Math.abs(x) > 10_000L || Math.abs(y) > 10_000L) {
            x /= 2L
            y /= 2L
        }
        return TrackClearanceVector(x, y)
    }

    /** The point of [line] nearest [point], the first of equals, unless it is one of the line's two ends. */
    private fun foot(point: CatalogPlanPoint, line: List<CatalogPlanPoint>): CatalogPlanPoint? {
        var least = Long.MAX_VALUE
        var best: CatalogPlanPoint? = null
        for (index in 0..<line.lastIndex) {
            val p = line[index]
            val way = TrackClearanceVector.between(p, line[index + 1])
            val length = way.dot(way)
            if (length <= 0L) continue
            val along = TrackClearanceVector.between(p, point).dot(way)
            val inside: Boolean
            val foot: CatalogPlanPoint
            if (along <= 0L) {
                foot = p
                inside = index > 0
            } else if (along >= length) {
                foot = line[index + 1]
                inside = index < line.size - 2
            } else {
                foot = CatalogPlanPoint(
                    p.x + Math.multiplyExact(way.dx, along) / length,
                    p.y + Math.multiplyExact(way.dy, along) / length,
                )
                inside = true
            }
            val squared = squaredDistance(point, foot)
            if (squared < least) {
                least = squared
                best = foot.takeIf { inside }
            }
        }
        return best
    }

    /** Whether segments [a]–[b] and [c]–[d] cross at a point inside both. */
    private fun cross(a: CatalogPlanPoint, b: CatalogPlanPoint, c: CatalogPlanPoint, d: CatalogPlanPoint): Boolean =
        side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0

    /** Which side of the line from [p] to [q] the point [r] is on: 1, −1, or 0 on it. */
    private fun side(p: CatalogPlanPoint, q: CatalogPlanPoint, r: CatalogPlanPoint): Int =
        java.lang.Long.signum(TrackClearanceVector.between(p, q).cross(TrackClearanceVector.between(p, r)))

    private fun squaredDistance(a: CatalogPlanPoint, b: CatalogPlanPoint): Long =
        TrackClearanceVector.between(a, b).let { it.dot(it) }

    // endregion

    // region The platform a line names

    /**
     * The platform the trains of [line]'s service [service] going [direction]
     * stand at when they call at stop [stop]: the one its preference for the
     * leg into that stop names, or at the first call of that direction the one
     * the leg the other way into it names (the train turned there). `null` when
     * no preference names one, or when it names a list.
     */
    fun designatedPlatform(line: PlatTransferLine, service: Int, direction: PaxJourneyDirection, stop: Int): PlatTransferPlatform? {
        val order = line.order(service, direction)
        val preferences = line.preferences(service)
        if (preferences.isEmpty()) return null
        val index = (1..order.lastIndex).firstOrNull { order[it] == stop }
        val previous = when {
            index != null -> order[index - 1]
            order.size > 1 && order[0] == stop -> order[1]
            else -> return null
        }
        // The leg's preference of no lane: where only its lanes name platforms, the trains stand at more than one.
        val preference = preferences.firstOrNull { it.from == previous && it.to == stop && it.lane == null }
        return preference?.takeIf { it.alternates.isEmpty() }?.platform
    }

    /** The platform [leg]'s trains stand at at station [station], the leg's `from` or `to`. */
    fun designatedPlatform(world: PlatTransferWorld, leg: PaxJourneyLeg, station: Long): PlatTransferPlatform? {
        val line = world.lines.firstOrNull { it.id == leg.line } ?: return null
        val service = line.service(leg.pattern) ?: return null
        val stop = line.stopsCalledAt(service).firstOrNull { line.stops[it] == station } ?: return null
        return designatedPlatform(line, service, leg.direction, stop)
    }

    /**
     * The change at one station from [arriving], the leg just ridden, to
     * [departing], the next one: [PlatTransferChange.UNKNOWN] unless both name
     * their platform there.
     */
    fun change(world: PlatTransferWorld, arriving: PaxJourneyLeg, departing: PaxJourneyLeg): PlatTransferChange {
        val a = designatedPlatform(world, arriving, arriving.to) ?: return PlatTransferChange.UNKNOWN
        val b = designatedPlatform(world, departing, departing.from) ?: return PlatTransferChange.UNKNOWN
        return change(world.network, a, b, world.climbSaving) ?: PlatTransferChange.UNKNOWN
    }

    /**
     * Each passenger line's calls at station [station], one for each service
     * and direction that stops there, by line, service and direction (outbound
     * first).
     */
    fun platformCalls(world: PlatTransferWorld, station: Long): List<PlatTransferCall> = buildList {
        for (line in world.lines) {
            if (line.isFreight) continue
            for (service in 0..<line.serviceCount) {
                val stop = line.stopsCalledAt(service).firstOrNull { line.stops[it] == station } ?: continue
                for (direction in PaxJourneyDirection.entries) {
                    val pattern = if (service == 0) null else service - 1L
                    add(PlatTransferCall(line.id, pattern, direction, designatedPlatform(line, service, direction, stop)))
                }
                // A ring has one service.
                if (line.isRing) break
            }
        }
    }

    // endregion
}

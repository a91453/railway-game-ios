package io.github.a91453.railwaygame

/*
 * Decision 1854: a station's storeys, the stairs, escalators and lifts between
 * them, and the malls under the street. A port of the state, saved form,
 * rules, path checks, midnight and validation of GameCore's
 * `City/UndergroundMall.swift`.
 *
 * Not ported, and left to GameCore: the commands that build and demolish, and
 * the queries that read the track and the ground (which storey a platform is
 * on, how near a tunnel is, what an escalator saves on a change of trains:
 * `PlatTransferClimbSaving` takes that one from the caller).
 * Nothing in the app builds underground yet.
 *
 * Pure values and whole numbers. GameCore stays the one authority; change iOS
 * first: the tests read the Swift source.
 */

/** A storey of a station, from the street down (iOS `StationLevelKind`). */
internal enum class StationLevelKind(val rawValue: Int) : MultiRegionEncodable {
    GROUND(0),
    B1(1),
    B2(2),
    B3(3),
    ;

    /** How far the storey's floor lies under the ground, in world units. */
    val depth: Long get() = rawValue * STOREY_DEPTH

    override fun toJson(): JsonValue = MultiRegionJson.number(rawValue.toLong())

    companion object {
        /** How far each storey's floor lies under the one above: 4 m. */
        const val STOREY_DEPTH: Long = PlatTransferRules.LEVEL_METRES * WorldCoordinate.UNITS_PER_METRE

        /** The deepest storey whose floor is no deeper than [depth] world units under the ground. */
        fun atDepth(depth: Long): StationLevelKind = entries[minOf(maxOf(0L, depth) / STOREY_DEPTH, 3L).toInt()]

        fun fromJson(json: JsonValue): StationLevelKind {
            val raw = MultiRegionJson.asLong(json)
            return entries.firstOrNull { it.rawValue.toLong() == raw } ?: throw MultiRegionDecodingException("$raw is not a StationLevelKind.")
        }
    }
}

/** What joins two storeys of a station (iOS `VerticalLinkKind`). */
internal enum class VerticalLinkKind(
    override val rawValue: String,
    /** What building one costs. */
    val price: Money,
    /** The upkeep a day. */
    val upkeep: Money,
    /** The seconds each 4 m of climb takes; `null` for a lift, which changes no walk. */
    val secondsPerStep: Long?,
    /** How many more may wait at the station for each one. */
    val capacity: Long,
) : MultiRegionRawValue {
    STAIRS("stairs", Money(200_000_000L), Money(5_000L), PlatTransferRules.CLIMB_SECONDS_PER_STEP, 50L),
    ESCALATOR("escalator", Money(800_000_000L), Money(30_000L), 20L, 250L),
    DIRECT_ESCALATOR("directEscalator", Money(2_500_000_000L), Money(70_000L), 12L, 500L),
    ACCESSIBLE_LIFT("accessibleLift", Money(1_200_000_000L), Money(40_000L), null, 0L),
}

/** Stairs, an escalator or a lift between two storeys (iOS `VerticalLink`). */
internal data class VerticalLink(
    val upper: StationLevelKind,
    val lower: StationLevelKind,
    val kind: VerticalLinkKind,
    val builtDay: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "upper" to upper.toJson(),
        "lower" to lower.toJson(),
        "kind" to kind.toJson(),
        "builtDay" to MultiRegionJson.number(builtDay),
    )

    companion object {
        fun fromJson(json: JsonValue): VerticalLink {
            val members = MultiRegionJsonObject(json)
            return VerticalLink(
                upper = StationLevelKind.fromJson(members.value("upper")),
                lower = StationLevelKind.fromJson(members.value("lower")),
                kind = members.enum("kind"),
                builtDay = members.long("builtDay"),
            )
        }
    }
}

/** What the company built under a station (iOS `StationUnderground`). */
internal data class StationUnderground(
    val station: StationID,
    /** The storeys its links and malls reach, but the ground. */
    val levels: Set<StationLevelKind> = emptySet(),
    /** In the order they were built. */
    val links: List<VerticalLink> = emptyList(),
) : MultiRegionEncodable {
    /** How many more may wait there for its links. */
    val capacity: Long get() = minOf(UndergroundRules.MAXIMUM_LINK_CAPACITY, links.sumOf { it.kind.capacity })

    /**
     * The seconds from storey [from] to storey [to] by the quickest way: the
     * station's own stairs, 30 a storey, or its links, each from end to end.
     */
    fun climbSeconds(from: StationLevelKind, to: StationLevelKind): Long {
        val ways = ArrayList<Triple<Int, Int, Long>>()
        for (lower in 1 until StationLevelKind.entries.size) ways.add(Triple(lower - 1, lower, PlatTransferRules.CLIMB_SECONDS_PER_STEP))
        for (link in links) {
            val seconds = link.kind.secondsPerStep ?: continue
            ways.add(Triple(link.upper.rawValue, link.lower.rawValue, seconds * (link.lower.rawValue - link.upper.rawValue)))
        }
        val best = LongArray(StationLevelKind.entries.size) { 1L shl 40 }
        best[from.rawValue] = 0L
        repeat(best.size - 1) {
            for ((a, b, seconds) in ways) {
                best[b] = minOf(best[b], best[a] + seconds)
                best[a] = minOf(best[a], best[b] + seconds)
            }
        }
        return best[to.rawValue]
    }

    /** The storeys from the top down; no `"links"` without any. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "station" to station.toJson(),
        "levels" to MultiRegionJson.array(levels.sorted()),
        "links" to if (links.isEmpty()) null else MultiRegionJson.array(links),
    )

    companion object {
        fun fromJson(json: JsonValue): StationUnderground {
            val members = MultiRegionJsonObject(json)
            return StationUnderground(
                station = StationID.fromJson(members.value("station")),
                levels = members.list("levels", StationLevelKind::fromJson).toSet(),
                links = members.optional("links")?.let { MultiRegionJson.list(it, VerticalLink::fromJson) } ?: emptyList(),
            )
        }
    }
}

/** What lines an underground mall (iOS `UndergroundMallStyle`). */
internal enum class UndergroundMallStyle(
    override val rawValue: String,
    /** What a bay costs on B1. */
    val pricePerBay: Money,
    /** A bay's upkeep a day. */
    val upkeepPerBay: Money,
) : MultiRegionRawValue {
    SHOPS("shops", Money(400_000_000L), Money(40_000L)),

    /** Walls and lights only: cheaper, and it takes in nothing. */
    PASSAGE("passage", Money(250_000_000L), Money(15_000L)),
}

/** A mall or passage under the street from one station to another (iOS `UndergroundMallSegment`). */
internal data class UndergroundMallSegment(
    val id: Long,
    /** The stations it joins, `a <= b`. */
    val a: StationID,
    val b: StationID,
    /** Its centre line from [a] to [b]. */
    val path: List<CatalogPlanPoint>,
    val level: StationLevelKind,
    /** Its bays, one for each whole 50 m. */
    val bays: Long,
    val style: UndergroundMallStyle,
    val builtDay: Long,
) : MultiRegionEncodable {
    fun joins(station: StationID): Boolean = a == station || b == station

    /** The upkeep a day. */
    val upkeep: Money get() = Money(Math.multiplyExact(style.upkeepPerBay.amount, bays))

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.number(id),
        "a" to a.toJson(),
        "b" to b.toJson(),
        "path" to JsonValue.Array(
            path.map { MultiRegionJson.obj("x" to MultiRegionJson.number(it.x), "y" to MultiRegionJson.number(it.y)) },
        ),
        "level" to level.toJson(),
        "bays" to MultiRegionJson.number(bays),
        "style" to style.toJson(),
        "builtDay" to MultiRegionJson.number(builtDay),
    )

    companion object {
        fun fromJson(json: JsonValue): UndergroundMallSegment {
            val members = MultiRegionJsonObject(json)
            return UndergroundMallSegment(
                id = members.long("id"),
                a = StationID.fromJson(members.value("a")),
                b = StationID.fromJson(members.value("b")),
                path = members.list("path") {
                    val point = MultiRegionJsonObject(it)
                    CatalogPlanPoint(point.long("x"), point.long("y"))
                },
                level = StationLevelKind.fromJson(members.value("level")),
                bays = members.long("bays"),
                style = members.enum("style"),
                builtDay = members.long("builtDay"),
            )
        }
    }
}

/** The rules of decision 1854 (iOS `UndergroundRules`). */
internal object UndergroundRules {
    /** The most of one kind of link a station may have. */
    const val MAXIMUM_LINKS_PER_KIND: Int = 8

    /** The most its links add to how many may wait at a station. */
    const val MAXIMUM_LINK_CAPACITY: Long = 4_000L

    /** The points of a mall's centre line, its length and a bay's, and the storeys it may be on. */
    val PATH_POINTS: IntRange = 2..16
    val MALL_METRES: LongRange = 50L..1_000L
    const val BAY_METRES: Long = 50L
    val MALL_LEVELS: ClosedRange<StationLevelKind> = StationLevelKind.B1..StationLevelKind.B2

    /** Of the people through a station who bought nothing in its own shops, how many walk through its malls, in thousandths. */
    const val WALKER_PERMILLE: Long = 500L

    /** What a customer of a mall spends, in cents. */
    const val CENTS_PER_CUSTOMER: Long = 200L

    /** The walkers a day at which a bay takes half its most. */
    const val HALF_WALKERS_PER_BAY: Long = 2_000L

    /** What a mall on a storey costs, in thousandths of one on B1. */
    fun pricePermille(level: StationLevelKind): Long = if (level > StationLevelKind.B1) 1_300L else 1_000L

    /** What a mall of [bays] bays costs. */
    fun price(bays: Long, level: StationLevelKind, style: UndergroundMallStyle): Money =
        Money(style.pricePerBay.amount * bays * pricePermille(level) / 1_000L)

    /** What [walkers] a day spend in [bays] bays of shops, in whole dollars (cents). */
    fun takings(walkers: Long, bays: Long): Money {
        val people = maxOf(0L, minOf(walkers, StationCommerceDay.MAXIMUM_PEOPLE))
        val half = HALF_WALKERS_PER_BAY * bays
        if (half <= 0L) return Money.ZERO
        return Money(CENTS_PER_CUSTOMER * (Math.multiplyExact(people, half) / (people + half)) / 100L * 100L)
    }
}

/** A day of an underground mall (iOS `UndergroundMallDay`). */
internal data class UndergroundMallDay(val walkers: Long, val takings: Money, val upkeep: Money) {
    val net: Money get() = takings - upkeep
}

/** Everything the company built underground (iOS `UndergroundLedger`). */
internal data class UndergroundLedger(
    /** The stations with links or malls, by ID. */
    val stations: List<StationUnderground> = emptyList(),
    /** By ID. */
    val malls: List<UndergroundMallSegment> = emptyList(),
    val nextMallID: Long = 1L,
) : MultiRegionEncodable {
    operator fun get(station: StationID): StationUnderground? = stations.firstOrNull { it.station == station }

    /** The malls that join station [id], by ID. */
    fun mallsAt(id: StationID): List<UndergroundMallSegment> = malls.filter { it.joins(id) }

    /** The storeys under the ground that [links] and the malls reach at station [id]. */
    fun reached(id: StationID, links: List<VerticalLink>): Set<StationLevelKind> =
        (mallsAt(id).map { it.level } + links.flatMap { listOf(it.upper, it.lower) }).toSet() - StationLevelKind.GROUND

    /** Station [id]'s links changed with [change] and its storeys brought up to date; dropped when it has neither. */
    fun updating(id: StationID, change: (List<VerticalLink>) -> List<VerticalLink> = { it }): UndergroundLedger {
        val links = change(this[id]?.links ?: emptyList())
        val levels = reached(id, links)
        val others = stations.filter { it.station != id }
        if (levels.isEmpty()) return copy(stations = others)
        return copy(stations = (others + StationUnderground(id, levels, links)).sortedBy { it.station })
    }

    /** Without the malls [gone] names. */
    fun removing(gone: (UndergroundMallSegment) -> Boolean): UndergroundLedger =
        malls.filter(gone).fold(copy(malls = malls.filterNot(gone))) { ledger, mall -> ledger.updating(mall.a).updating(mall.b) }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "stations" to if (stations.isEmpty()) null else MultiRegionJson.array(stations),
        "malls" to if (malls.isEmpty()) null else MultiRegionJson.array(malls),
        "nextMallID" to MultiRegionJson.number(nextMallID),
    )

    companion object {
        /** Of a world that never built a mall and has no links: a save writes nothing of it. */
        val EMPTY = UndergroundLedger()

        fun fromJson(json: JsonValue): UndergroundLedger {
            val members = MultiRegionJsonObject(json)
            return UndergroundLedger(
                stations = members.optional("stations")?.let { MultiRegionJson.list(it, StationUnderground::fromJson) } ?: emptyList(),
                malls = members.optional("malls")?.let { MultiRegionJson.list(it, UndergroundMallSegment::fromJson) } ?: emptyList(),
                nextMallID = members.long("nextMallID"),
            )
        }
    }
}

/** Plan geometry of the malls' centre lines, in whole world units (iOS `UndergroundPath`). */
internal object UndergroundPath {
    /** The length of [path], each leg rounded down. */
    fun length(path: List<CatalogPlanPoint>): Long = path.zipWithNext().sumOf { (p, q) -> FixedPoint.squareRoot(squared(p, q)) }

    fun squared(p: CatalogPlanPoint, q: CatalogPlanPoint): Long {
        val dx = p.x - q.x
        val dy = p.y - q.y
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
    }

    /** The point of the leg [p]–[q] nearest [point]. */
    fun foot(point: CatalogPlanPoint, p: CatalogPlanPoint, q: CatalogPlanPoint): CatalogPlanPoint {
        val ux = q.x - p.x
        val uy = q.y - p.y
        val whole = Math.addExact(Math.multiplyExact(ux, ux), Math.multiplyExact(uy, uy))
        if (whole <= 0L) return p
        val along = dot(point.x - p.x, point.y - p.y, ux, uy).coerceIn(0L, whole)
        return CatalogPlanPoint(p.x + part(ux, along, whole), p.y + part(uy, along, whole))
    }

    private fun dot(ax: Long, ay: Long, bx: Long, by: Long): Long =
        Math.addExact(Math.multiplyExact(ax, bx), Math.multiplyExact(ay, by))

    /** `value × along ÷ whole`, rounded to the nearest. */
    private fun part(value: Long, along: Long, whole: Long): Long {
        val size = FixedPoint.roundedProduct(Math.abs(value), along, whole)
        return if (value < 0L) -size else size
    }

    private fun side(p: CatalogPlanPoint, q: CatalogPlanPoint, r: CatalogPlanPoint): Int = java.lang.Long.signum(
        Math.subtractExact(Math.multiplyExact(q.x - p.x, r.y - p.y), Math.multiplyExact(q.y - p.y, r.x - p.x)),
    )

    /** Whether legs [a]–[b] and [c]–[d] cross at a point inside both. */
    fun cross(a: CatalogPlanPoint, b: CatalogPlanPoint, c: CatalogPlanPoint, d: CatalogPlanPoint): Boolean =
        side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0

    /** Whether legs [a]–[b] and [c]–[d] come nearer each other than [reach]. */
    fun near(a: CatalogPlanPoint, b: CatalogPlanPoint, c: CatalogPlanPoint, d: CatalogPlanPoint, reach: Long): Boolean {
        if (minOf(a.x, b.x) - reach >= maxOf(c.x, d.x) || minOf(c.x, d.x) - reach >= maxOf(a.x, b.x) ||
            minOf(a.y, b.y) - reach >= maxOf(c.y, d.y) || minOf(c.y, d.y) - reach >= maxOf(a.y, b.y)
        ) {
            return false
        }
        if (cross(a, b, c, d)) return true
        return listOf(Triple(a, c, d), Triple(b, c, d), Triple(c, a, b), Triple(d, a, b)).any { (point, p, q) ->
            squared(point, foot(point, p, q)) < reach * reach
        }
    }

    /** Whether [path] is a street one can walk: no two points alike in a row, no turn sharper than a right angle, never across itself. */
    fun isWalkable(path: List<CatalogPlanPoint>): Boolean {
        val legs = path.zipWithNext()
        if (legs.any { it.first == it.second }) return false
        for ((first, next) in legs.zipWithNext()) {
            val turn = dot(
                first.second.x - first.first.x, first.second.y - first.first.y,
                next.second.x - next.first.x, next.second.y - next.first.y,
            )
            if (turn < 0L) return false
        }
        for (i in legs.indices) {
            for (j in i + 2 until legs.size) {
                if (near(legs[i].first, legs[i].second, legs[j].first, legs[j].second, reach = 1L)) return false
            }
        }
        return true
    }
}

/** What `UndergroundMall.swift` adds to `GameWorld`, on values. */
internal object UndergroundLedgerEngine {
    /** The bays of a mall along [path] on [level], or `null` when no mall may be so, wherever its stations are. */
    fun bays(path: List<CatalogPlanPoint>, level: StationLevelKind, bounds: CatalogWorldBounds): Long? {
        if (level !in UndergroundRules.MALL_LEVELS || path.size !in UndergroundRules.PATH_POINTS ||
            !path.all { LandBlocksEngine.contains(bounds, it) } || !UndergroundPath.isWalkable(path)
        ) {
            return null
        }
        val unit = WorldCoordinate.UNITS_PER_METRE
        val length = UndergroundPath.length(path)
        if (length < UndergroundRules.MALL_METRES.first * unit || length > UndergroundRules.MALL_METRES.last * unit) return null
        return length / (UndergroundRules.BAY_METRES * unit)
    }

    /**
     * A day of [mall]. [restingPeople] is how many of the people through a
     * station that day bought nothing in its own shops: half of them go by the
     * malls, split between the station's malls with shops by their bays.
     */
    fun mallDay(
        ledger: UndergroundLedger,
        mall: UndergroundMallSegment,
        rules: WorldRuleModifiers,
        restingPeople: (StationID) -> Long,
    ): UndergroundMallDay {
        var walkers = 0L
        val shops = mall.style == UndergroundMallStyle.SHOPS
        if (shops) {
            for (station in listOf(mall.a, mall.b).distinct()) {
                val bays = ledger.mallsAt(station).sumOf { if (it.style == UndergroundMallStyle.SHOPS) it.bays else 0L }
                walkers += Math.multiplyExact(restingPeople(station), UndergroundRules.WALKER_PERMILLE) / 1_000L * mall.bays / bays
            }
        }
        return UndergroundMallDay(
            walkers = walkers,
            takings = OperationsEngine.wholeDollars(rules.revenue(UndergroundRules.takings(walkers, if (shops) mall.bays else 0L)).amount),
            upkeep = OperationsEngine.wholeDollars(rules.maintenanceCost(mall.upkeep).amount),
        )
    }

    /** The day's one ledger row at [time], or `null` when there is nothing to settle (iOS `settleUnderground(day:time:)`). */
    fun dailyEntry(ledger: UndergroundLedger, time: GameTime, rules: WorldRuleModifiers, restingPeople: (StationID) -> Long): LedgerEntry? {
        if (ledger == UndergroundLedger.EMPTY) return null
        val days = ledger.malls.map { mallDay(ledger, it, rules, restingPeople) }
        val takings = days.fold(Money.ZERO) { sum, day -> sum + day.takings }
        val malls = days.fold(Money.ZERO) { sum, day -> sum + day.upkeep }
        val upkeep = ledger.stations.flatMap { it.links }.fold(Money.ZERO) { sum, link -> sum + link.kind.upkeep }
        val links = OperationsEngine.wholeDollars(rules.maintenanceCost(upkeep).amount)
        if (takings <= Money.ZERO && malls <= Money.ZERO && links <= Money.ZERO) return null
        return LedgerEntry(
            kind = LedgerEntry.Kind.DAILY_UNDERGROUND,
            time = time,
            amount = takings - malls - links,
            breakdown = listOf(
                LedgerLine(LedgerItem.UNDERGROUND_MALL_REVENUE, takings),
                LedgerLine(LedgerItem.UNDERGROUND_MALL_UPKEEP, Money.ZERO - malls),
                LedgerLine(LedgerItem.VERTICAL_LINK_UPKEEP, Money.ZERO - links),
            ),
        )
    }

    /** Takes away what is under station [id], which is being removed: its links and the malls that join it (iOS `forgetUnderground(of:)`). */
    fun forget(world: GameWorldEngine.GameWorld, id: StationID) {
        val ledger = world.underground
        if (ledger[id] == null) return
        val removed = ledger.mallsAt(id)
        world.underground = ledger.removing { it.joins(id) }.updating(id) { emptyList() }
        for (mall in removed) GameWorldEngine.disposeAsset(world, BuildingSaleAssetKind.UNDERGROUND_MALL, mall.id)
        GameWorldEngine.disposeAsset(world, BuildingSaleAssetKind.VERTICAL_LINK, id.rawValue)
    }

    /** Why what is built underground breaks a rule, or `null` (iOS `undergroundProblem()`). */
    fun problem(world: GameWorldEngine.GameWorld): String? {
        val ledger = world.underground
        if (ledger == UndergroundLedger.EMPTY) return null
        val today = GameWorldEngine.dayIndex(world.clock.now)
        fun takesPassengers(id: StationID): Boolean = GameWorldEngine.station(world, id)?.let { !it.isDepot && !it.isSignal } ?: false
        if (!GameWorldEngine.isStrictlyIncreasing(ledger.malls.map { it.id }, below = ledger.nextMallID) || ledger.nextMallID < 1L) {
            return "Underground mall IDs must be unique, ascending and below the next one."
        }
        for (mall in ledger.malls) {
            if (mall.a > mall.b || !takesPassengers(mall.a) || !takesPassengers(mall.b) || mall.builtDay > today ||
                bays(mall.path, mall.level, world.bounds) != mall.bays
            ) {
                return "Underground mall ${mall.id} must join two stations along a path a mall may take, with a bay for each 50 m."
            }
        }
        if (!ledger.stations.zipWithNext().all { (first, second) -> first.station < second.station }) {
            return "What is under the stations must be listed once each, by ascending station."
        }
        for (entry in ledger.stations) {
            if (!takesPassengers(entry.station) || entry.levels.isEmpty() || entry.levels != ledger.reached(entry.station, entry.links)) {
                return "Station ${entry.station.rawValue}'s storeys must be those its links and malls reach."
            }
            if (!entry.links.all { it.upper < it.lower && it.builtDay <= today } ||
                VerticalLinkKind.entries.any { kind -> entry.links.count { it.kind == kind } > UndergroundRules.MAXIMUM_LINKS_PER_KIND }
            ) {
                return "Station ${entry.station.rawValue}'s links must go down, and be no more than a station may have."
            }
        }
        if (!ledger.malls.all { ledger[it.a] != null && ledger[it.b] != null }) {
            return "A station with an underground mall must list the mall's storey."
        }
        return null
    }
}

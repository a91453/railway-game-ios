package io.github.a91453.railwaygame

/*
 * Decision 2157 (iOS decision 470): passenger routes worked out ahead, apart
 * from the tick that needs them. A 1:1 port of GameCore's
 * `Passenger/PassengerRouteCache.swift`, with the `PassengerRouteMemo` of
 * `PassengerRoutes.swift` it hands from one world to another.
 *
 * A network plan's routes depend only on the part of the route graph their
 * origin is in, so whoever works them out, at any time, works out the same
 * ones. Building a graph and searching it stay outside: [PaxRouteCacheSource]
 * answers for them, and a choice is whatever type it gives.
 *
 * Pure values, whole numbers only: what Swift changes in place comes back as a
 * new value. GameCore stays the one authority, and nothing in the app reads
 * this yet. Change iOS first: the tests read the Swift source.
 */

/** A walk from a station to another nearby, to change trains there (iOS `PassengerWalk`). */
internal data class PaxRouteCacheWalk(val to: Long, val seconds: Long, val tier: PlatTransferTier)

/** What a route search reads of one way of a line's service (iOS `PassengerRouteMemo.Path`). */
internal data class PaxRouteCacheSearchedPath(
    val line: Long,
    /** `null` for the line's own service; otherwise its pattern's index. */
    val pattern: Long?,
    val direction: PaxJourneyDirection,
    /** The stations called at, in order; at least one. */
    val stations: List<Long>,
    val runSeconds: List<Long>,
    val headway: Long,
    val isRing: Boolean,
    val dwellSeconds: Long = 60L,
    /**
     * The platform its trains stand at at each call its line names one for;
     * empty when it names none. Decision 2168: a change's cost is looked up
     * by them.
     */
    val platforms: List<PlatTransferPlatform?> = emptyList(),
)

/** One way of a line's service on the route graph (iOS `PassengerRouteGraph.ServicePath`). */
internal data class PaxRouteCachePath(
    val searched: PaxRouteCacheSearchedPath,
    /** Passengers its trains carry a day each way. */
    val dailyCapacity: Long = 0L,
)

/** The route graph of one minute (iOS `PassengerRouteGraph`, without what is derived from these). */
internal data class PaxRouteCacheGraph(
    val paths: List<PaxRouteCachePath>,
    /** From each open served station, the others a walk away. */
    val walks: Map<Long, List<PaxRouteCacheWalk>> = emptyMap(),
    /** Served stations where nobody boards, alights or changes. */
    val closed: Set<Long> = emptySet(),
    /** The change between each two named platforms of one station that calls of two lines stand at. */
    val platformChanges: Map<Pair<PlatTransferPlatform, PlatTransferPlatform>, PlatTransferChange> = emptyMap(),
)

/** A connected part of a graph, its stations joined by paths and walks (iOS `PassengerRouteMemo.Component`). */
internal data class PaxRouteCachePart(
    val paths: List<PaxRouteCacheSearchedPath>,
    val walks: Map<Long, List<PaxRouteCacheWalk>>,
    val closed: Set<Long>,
    /** Decision 2168: the changes between named platforms at its own stations only. */
    val platformChanges: Map<Pair<PlatTransferPlatform, PlatTransferPlatform>, PlatTransferChange>,
)

/** A pair of stations with passengers from one to the other. */
internal data class PaxRouteCachePair(val origin: Long, val destination: Long)

/**
 * The route choices already worked out, by the connected part of the graph
 * their origin is in (iOS `PassengerRouteMemo`). The parts of the last
 * [GENERATIONS] graphs are kept, so a plan at night does not drop the day's.
 */
internal class PaxRouteCacheMemo<Choice> private constructor(
    /** The graph last used. */
    val graph: PaxRouteCacheGraph?,
    private val parts: List<PaxRouteCachePart>,
    /** The choices from origins in each of [parts]. */
    private val choicesByPart: List<Map<PaxRouteCachePair, List<Choice>>>,
    /** Each served station's part, by index in [parts]. */
    private val partOf: Map<Long, Int>,
    /** The choices from origins the graph does not serve. */
    private val unserved: Map<PaxRouteCachePair, List<Choice>>,
    /** The parts of earlier graphs. */
    private val kept: Map<PaxRouteCachePart, Kept<Choice>>,
    private val generation: Long,
) {
    /** A part's choices, and the number of the last graph that had it. */
    private class Kept<Choice>(val choices: Map<PaxRouteCachePair, List<Choice>>, val generation: Long)

    constructor() : this(null, emptyList(), emptyList(), emptyMap(), emptyMap(), emptyMap(), 0L)

    /** How many pairs' choices are held, for the current graph and kept. */
    val count: Int get() = unserved.size + choicesByPart.sumOf { it.size } + kept.values.sumOf { it.choices.size }

    /** The choices worked out between [pair]'s stations on the graph last used, or `null`. */
    operator fun get(pair: PaxRouteCachePair): List<Choice>? {
        val part = partOf[pair.origin] ?: return unserved[pair]
        return choicesByPart[part][pair]
    }

    /** Whether choices from [origin] are held for its part of the graph last used. */
    fun hasChoices(origin: Long): Boolean {
        val part = partOf[origin] ?: return false
        return choicesByPart[part].keys.any { it.origin == origin }
    }

    /** With [choices] put in, over any held for the same pairs. */
    fun with(choices: Map<PaxRouteCachePair, List<Choice>>): PaxRouteCacheMemo<Choice> {
        val byPart = choices.entries.groupBy({ partOf[it.key.origin] }, { it.toPair() })
        return PaxRouteCacheMemo(
            graph, parts, choicesByPart.mapIndexed { part, held -> held + byPart[part].orEmpty() },
            partOf, unserved + byPart[null].orEmpty(), kept, generation,
        )
    }

    /** Goes on to [graph], keeping the choices of each of its parts a graph in reach had. */
    fun use(graph: PaxRouteCacheGraph): PaxRouteCacheMemo<Choice> {
        if (this.graph == graph) return this
        val stowed = stowed()
        val next = generation + 1L
        val (parts, partOf) = components(graph)
        val inUse = parts.toSet()
        return PaxRouteCacheMemo(
            graph, parts, parts.map { stowed[it]?.choices.orEmpty() }, partOf, emptyMap(),
            stowed.filter { (part, entry) -> part !in inUse && next - entry.generation < GENERATIONS }, next,
        )
    }

    /** With the choices [other] worked out for the pairs this one has not. */
    fun absorb(other: PaxRouteCacheMemo<Choice>): PaxRouteCacheMemo<Choice> {
        val byPart = choicesByPart.toMutableList()
        val keeping = HashMap(kept)
        for ((part, entry) in other.stowed()) {
            val index = parts.indexOf(part)
            if (index >= 0) {
                byPart[index] = entry.choices + byPart[index]
            } else {
                val mine = keeping[part]
                keeping[part] = Kept(entry.choices + mine?.choices.orEmpty(), maxOf(mine?.generation ?: generation, generation))
            }
        }
        return PaxRouteCacheMemo(graph, parts, byPart, partOf, unserved, keeping, generation)
    }

    /** [kept] with the current graph's parts. */
    private fun stowed(): Map<PaxRouteCachePart, Kept<Choice>> =
        kept + parts.zip(choicesByPart) { part, choices -> part to Kept(choices, generation) }

    companion object {
        /** How many graphs back a part last used is kept. */
        const val GENERATIONS = 4L

        /** The connected parts of [graph], in the order of their first paths, and each served station's. */
        fun components(graph: PaxRouteCacheGraph): Pair<List<PaxRouteCachePart>, Map<Long, Int>> {
            val parent = HashMap<Long, Long>()
            fun root(station: Long): Long {
                var top = station
                while (parent.getValue(top) != top) top = parent.getValue(top)
                var step = station
                while (step != top) step = parent.put(step, top)!!
                return top
            }
            fun join(a: Long, b: Long) {
                val left = root(a)
                val right = root(b)
                if (left != right) parent[maxOf(left, right)] = minOf(left, right)
            }
            for ((path) in graph.paths) {
                for (station in path.stations) parent.putIfAbsent(station, station)
                for (index in 1..path.stations.lastIndex) join(path.stations[index - 1], path.stations[index])
            }
            for ((from, walks) in graph.walks) {
                for (walk in walks) if (from in parent && walk.to in parent) join(from, walk.to)
            }
            val index = HashMap<Long, Int>()
            val paths = ArrayList<MutableList<PaxRouteCacheSearchedPath>>()
            for ((path) in graph.paths) {
                val part = index.getOrPut(root(path.stations.first())) { paths.size }
                if (part == paths.size) paths += mutableListOf<PaxRouteCacheSearchedPath>()
                paths[part] += path
            }
            val partOf = parent.keys.toList().associateWith { index.getValue(root(it)) }
            val stations = partOf.keys.groupBy { partOf.getValue(it) }
            // Both platforms of a pair are the station's their calls are at.
            val changes = graph.platformChanges.entries.groupBy { partOf[it.key.first.station] }
            val parts = paths.mapIndexed { part, own ->
                val served = stations.getValue(part)
                PaxRouteCachePart(
                    own,
                    walks = served.filter { it in graph.walks }.associateWith { graph.walks.getValue(it) },
                    closed = served.filter { it in graph.closed }.toSet(),
                    platformChanges = changes[part].orEmpty().associate { it.toPair() },
                )
            }
            return parts to partOf
        }
    }
}

/** Route choices worked out apart from a world's own ticks, to give it (iOS `PassengerRouteCache`). */
internal data class PaxRouteCache<Choice>(val memo: PaxRouteCacheMemo<Choice>) {
    /** How many station pairs' routes it holds. */
    val pairs: Int get() = memo.count
}

/**
 * The routes a world's next plan would work out afresh (iOS
 * `PassengerRoutesToWorkOut`). Two are equal when their time and origins are:
 * the graph follows from them.
 */
internal class PaxRouteCacheWork(
    val time: GameTime,
    /** The stations to work the routes out from, by ascending ID. */
    val origins: List<Long>,
    /** The route graph of [time], built once and shared by every part of the work. */
    val graph: PaxRouteCacheGraph,
) {
    override fun equals(other: Any?): Boolean = other is PaxRouteCacheWork && time == other.time && origins == other.origins

    override fun hashCode(): Int = 31 * time.hashCode() + origins.hashCode()

    override fun toString(): String = "PaxRouteCacheWork($time, $origins)"
}

/** A game clock: when it is, and how fast its ticks run (iOS `GameClock`). */
internal data class PaxRouteCacheClock(
    val now: GameTime,
    /** Tenths of a game second a tick runs; 0 while paused (iOS `GameSpeed.tenthsPerTick`). */
    val tenthsPerTick: Long,
    /** Tenths run that do not make a second yet, 0 to 9. */
    val pendingTenths: Long = 0L,
) {
    /**
     * The whole seconds [ticks] ticks run (iOS `basicSteps(forTicks:)`), or
     * `null` when the clock cannot hold them.
     */
    fun seconds(ticks: Long): Long? {
        require(ticks >= 0L) { "seconds needs a non-negative tick count" }
        val whole = tenthsPerTick / 10L
        val part = tenthsPerTick % 10L
        val tenths = ticks % 10L * part + pendingTenths
        return try {
            val seconds = Math.addExact(Math.multiplyExact(ticks, whole), ticks / 10L * part + tenths / 10L)
            Math.addExact(now.seconds, seconds)
            seconds
        } catch (_: ArithmeticException) {
            null
        }
    }
}

/** A station's passengers, as a plan's routes see them. */
internal data class PaxRouteCacheStation(
    val station: Long,
    /** Whether it has demand, so trips start and end there. */
    val hasDemand: Boolean,
    /** Whether its operation lets passengers in (iOS `allowsEntry(at:)`). */
    val allowsEntry: Boolean = true,
)

/** The part of a world [PassengerRouteCacheEngine] reads. */
internal data class PaxRouteCacheWorld<Choice>(
    val routingMode: PaxJourneyRoutingMode,
    val clock: PaxRouteCacheClock,
    val stations: List<PaxRouteCacheStation>,
    /**
     * Whether the plan kept is the one a tick now would use: worked out, from
     * what the world still is, for its demand day (iOS `passengerPlan`'s
     * `plan`, `key` and `day`).
     */
    val isPlanCurrent: Boolean,
    val memo: PaxRouteCacheMemo<Choice> = PaxRouteCacheMemo(),
)

/** What answers for a world's lines and its route search. */
internal interface PaxRouteCacheSource<Choice> {
    /** Each line's service level at [time], in the lines' order; `null` for a line that does not run (iOS `serviceLevels(at:)`). */
    fun serviceLevels(time: GameTime): List<Any?>

    /** The route graph at [time] (iOS `PassengerRouteGraph(world:at:)`). */
    fun graph(time: GameTime): PaxRouteCacheGraph

    /** The route choices from [origin] to [destination] on [graph], none when there is no way (iOS `passengerRouteChoices`). */
    fun choices(graph: PaxRouteCacheGraph, origin: Long, destination: Long): List<Choice>
}

/** What `PassengerRouteCache.swift` adds to `GameWorld`, on values. */
internal object PassengerRouteCacheEngine {
    /** The route choices [world] has worked out so far. */
    fun <Choice> cache(world: PaxRouteCacheWorld<Choice>): PaxRouteCache<Choice> = PaxRouteCache(world.memo)

    /**
     * The routes the plans of the next [ticks] ticks would work out afresh, the
     * first ones only: the plan's now when the one kept is not current, or else
     * the plan's at the first minute in those ticks whose service levels differ
     * from now's. `null` when they are kept already, or when the game routes
     * passengers by line only.
     */
    fun <Choice> routesToWorkOut(world: PaxRouteCacheWorld<Choice>, source: PaxRouteCacheSource<Choice>, ticks: Long = 1L): PaxRouteCacheWork? {
        if (world.routingMode != PaxJourneyRoutingMode.NETWORK) return null
        val times = listOfNotNull(world.clock.now.takeIf { !world.isPlanCurrent }, firstChange(world.clock, source, ticks))
        for (time in times) {
            val graph = source.graph(time)
            if (graph.paths.isEmpty()) continue
            val memo = world.memo.use(graph)
            val origins = origins(world.stations).filterNot(memo::hasChoices)
            if (origins.isNotEmpty()) return PaxRouteCacheWork(time, origins, graph)
        }
        return null
    }

    /** The first whole minute after now within [ticks] ticks whose service levels differ from now's. */
    private fun firstChange(clock: PaxRouteCacheClock, source: PaxRouteCacheSource<*>, ticks: Long): GameTime? {
        val seconds = clock.seconds(ticks) ?: return null
        if (seconds <= 0L) return null
        val levels = source.serviceLevels(clock.now)
        val end = clock.now.seconds + seconds
        val minute = GameTime.SECONDS_PER_MINUTE
        var time = Math.multiplyExact(clock.now.seconds / minute + 1L, minute)
        while (time < end) {
            if (source.serviceLevels(GameTime(time)) != levels) return GameTime(time)
            time = Math.addExact(time, minute)
        }
        return null
    }

    /**
     * The routes from each of [origins] (all of [work]'s when `null`) to every
     * station with passengers, on [work]'s graph. Changes nothing, so several
     * can be worked out at once.
     */
    fun <Choice> workOut(
        work: PaxRouteCacheWork,
        stations: List<PaxRouteCacheStation>,
        source: PaxRouteCacheSource<Choice>,
        origins: List<Long>? = null,
    ): PaxRouteCache<Choice> {
        val destinations = stations.filter { it.hasDemand }.map { it.station }
        val choices = LinkedHashMap<PaxRouteCachePair, List<Choice>>()
        for (origin in origins ?: work.origins) {
            for (destination in destinations) {
                val pair = PaxRouteCachePair(origin, destination)
                if (pair !in choices) choices[pair] = source.choices(work.graph, origin, destination)
            }
        }
        return PaxRouteCache(PaxRouteCacheMemo<Choice>().use(work.graph).with(choices))
    }

    /** [world] keeping the routes in [cache] for the plans to come. Changes nothing a plan gives. */
    fun <Choice> take(world: PaxRouteCacheWorld<Choice>, cache: PaxRouteCache<Choice>): PaxRouteCacheWorld<Choice> =
        world.copy(memo = world.memo.absorb(cache.memo))

    /** The stations a network plan asks routes from, by ascending ID. */
    private fun origins(stations: List<PaxRouteCacheStation>): List<Long> =
        stations.filter { it.hasDemand && it.allowsEntry }.map { it.station }.sorted()
}

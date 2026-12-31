package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.LineRoutePreferenceEngine.Leg
import io.github.a91453.railwaygame.LineRoutePreferenceEngine.LineRoutePreference as Preference
import io.github.a91453.railwaygame.LineRoutePreferenceEngine.MAXIMUM_ALTERNATES
import io.github.a91453.railwaygame.LineRunsEngine.LineRun
import io.github.a91453.railwaygame.LineRunsEngine.RunLane
import kotlin.math.abs

internal object RealLineAcquisitionRoutes {
    fun routePreferences(
        platformsOf: Map<Int, List<TrackPlatform>>, stops: Int, keepingRight: Boolean = false, onLoops: Boolean = false,
        /** Decision 2416: or the loops of these stops only. */
        loopStops: Set<Int> = emptySet(),
    ) = buildList {
        for ((stop, platforms) in platformsOf.toSortedMap()) {
            if (platforms.size <= 1) continue
            val between = stop > 0 && stop < stops - 1
            val loops = if ((onLoops || stop in loopStops) && between && platforms.size >= 4) 2 else 0
            val down = if (between && keepingRight) loops + 1 else loops
            val up = if (between && keepingRight) loops else if (stop == 0) 0 else loops + 1
            if (stop > 0) add(Preference(stop - 1, stop, platform = platforms[down]))
            if (stop < stops - 1) add(Preference(stop + 1, stop, platform = platforms[up]))
        }
    }

    fun standingAlternates(
        runs: List<LineRun>, preferences: List<Preference>, platformsOf: Map<Int, List<TrackPlatform>>, stops: Int,
    ): List<Preference> {
        val standing = runs.flatMap { listOf(it.from, it.to) }.filter { it in 1 until stops - 1 }.toSet()
        val ending = runs.mapNotNull { run ->
            val calls = run.calls
            if (run.to in standing && calls.size >= 2) calls[calls.size - 2] to run.to else null
        }.toSet()
        return preferences.map { own ->
            if (own.to !in standing || own.alternates.isNotEmpty()) return@map own
            val all = platformsOf[own.to] ?: return@map own
            val ends = (own.from to own.to) in ending
            if (all.size > MAXIMUM_ALTERNATES + 1) {
                if (!ends) return@map own
                val mains = preferences.filter {
                    it.to == own.to && it.lane == own.lane && (it.from to it.to) !in ending
                }.map { it.platform }.toSet()
                val loops = all.asReversed().filter { it !in mains }.take(MAXIMUM_ALTERNATES + 1)
                return@map own.copy(platform = loops.firstOrNull() ?: return@map own, alternates = loops.drop(1))
            }
            val step = if (own.to > own.from) 1 else -1
            val first = preferences.firstOrNull {
                ends && it.from == own.to + step && it.to == own.to && it.lane == own.lane
            }?.platform ?: own.platform
            val others = (listOf(own.platform) + all).distinct().filter { it != first }.take(MAXIMUM_ALTERNATES)
            if (others.isEmpty()) own else own.copy(platform = first, alternates = others)
        }
    }

    fun releasedFromOwnPlatforms(preferences: List<Preference>, stops: Set<Int>): List<Preference> {
        val own = preferences.groupBy { it.to to it.lane }.mapValues { (_, values) ->
            values.flatMap { listOf(it.platform) + it.alternates }.toSet()
        }
        return preferences.map {
            if (it.to !in stops || it.alternates.isEmpty()) return@map it
            val others = own.getValue(it.to to it.lane) - it.platform
            val listed = it.alternates.toSet()
            if (listed.size == it.alternates.size && others.containsAll(listed) &&
                listed.size == minOf(others.size, MAXIMUM_ALTERNATES)
            ) it.copy(alternates = emptyList()) else it
        }
    }

    fun preferring(preferences: List<Preference>, stop: Int, platform: TrackPlatform, alternates: List<TrackPlatform>) =
        preferences.map {
            if (it.to != stop) it else it.copy(
                tracks = if (it.tracks.lastOrNull()?.edge == platform.edge) it.tracks else emptyList(),
                platform = platform, alternates = alternates,
            )
        }

    fun passingLegs(runs: List<LineRun>, preferences: List<Preference>): List<Preference> {
        val found = linkedMapOf<Leg, Preference>()
        for (run in runs) {
            val step = if (run.to >= run.from) 1 else -1
            for ((from, to) in run.calls.zipWithNext()) {
                if (abs(to - from) <= 1) continue
                val into = preferences.filter { it.from == to - step && it.to == to }
                val own = into.firstOrNull { it.lane == run.lane } ?: into.firstOrNull { it.lane == null } ?: continue
                val pass = own.copy(from = from, tracks = emptyList())
                found.putIfAbsent(pass.leg, pass)
            }
        }
        return found.values.toList()
    }

    fun legs(own: List<Preference>, onTrack: List<Preference>): List<Preference> {
        val keys = onTrack.map { it.leg }.toSet()
        return own.filter { it.leg !in keys } + onTrack
    }

    fun turned(run: LineRun, last: Int) = run.copy(
        from = last - run.from, to = last - run.to, passes = run.passes.map { last - it },
        way = when (run.way) {
            null -> null
            EmptyRunPlatRingDirection.INNER -> EmptyRunPlatRingDirection.OUTER
            EmptyRunPlatRingDirection.OUTER -> EmptyRunPlatRingDirection.INNER
        },
    )

    data class Track(val lane: RunLane, val up: Boolean)
    data class At(val stop: Int, val track: Track, val platform: TrackPlatform)

    interface Network {
        fun length(edge: TrackEdgeID): Long?
        fun transitions(after: TrackTraversal): List<TrackTraversal>
    }

    fun quadRoutePreferences(
        tracks: Map<TrackEdgeID, Track>, platforms: List<At>, runs: List<LineRun>, stops: Int,
        lineRunsUp: Boolean, allowed: Set<TrackEdgeID> = tracks.keys, world: Network,
    ): List<Preference> {
        if (stops < 2) return emptyList()
        val byTrack = platforms.groupBy { it.stop to it.track }.mapValues { (_, values) ->
            values.minWith(compareBy({ it.platform.edge.number }, { it.platform.start })).platform
        }
        val legs = linkedSetOf<Leg>()
        for (i in 0 until stops - 1) {
            for ((from, to) in listOf(i to i + 1, i + 1 to i)) {
                for (lane in listOf(null, RunLane.LOCAL, RunLane.EXPRESS)) legs.add(Leg(from, to, lane))
            }
        }
        for (run in runs) if (run.way == null) {
            for ((from, to) in run.calls.zipWithNext()) if (abs(to - from) > 1) legs.add(Leg(from, to, run.lane))
        }
        return legs.mapNotNull { leg ->
            val up = (leg.to > leg.from) == lineRunsUp
            val track = Track(leg.lane ?: RunLane.LOCAL, up)
            val destination = byTrack[leg.to to track] ?: return@mapNotNull null
            val home = if (leg.from == 0 || leg.from == stops - 1) track.copy(up = !up) else track
            val origin = byTrack[leg.from to home] ?: byTrack[leg.from to track] ?: return@mapNotNull null
            val start = TrackTraversal(origin.edge, if (up) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD)
            val walk = quadWalk(start, destination.edge, setOf(track, tracks[origin.edge] ?: track), tracks, allowed, world)
            Preference(leg.from, leg.to, walk.orEmpty(), destination, lane = leg.lane)
        }
    }

    fun quadWalk(
        start: TrackTraversal, goal: TrackEdgeID, keeping: Set<Track>, tracks: Map<TrackEdgeID, Track>,
        allowed: Set<TrackEdgeID>, world: Network,
    ): List<TrackTraversal>? {
        val best = mutableMapOf(start to 0.0)
        val before = mutableMapOf<TrackTraversal, TrackTraversal>()
        val open = linkedSetOf(start)
        while (open.isNotEmpty()) {
            val current = open.minWith(compareBy({ best.getValue(it) }, { it.edge.number }))
            open.remove(current)
            if (current.edge == goal) return generateSequence(current) { before[it] }.toList().asReversed()
            for (next in world.transitions(current)) {
                if (next.edge !in allowed) continue
                val track = tracks[next.edge]
                val length = (world.length(next.edge) ?: 0L).toDouble()
                val cost = if (track != null && track !in keeping) length + 1e12 else length
                val reach = best.getValue(current) + cost
                if (reach < (best[next] ?: Double.POSITIVE_INFINITY)) {
                    best[next] = reach
                    before[next] = current
                    open.add(next)
                }
            }
        }
        return null
    }

    /**
     * Decision 2416: the legs of a line over a stretch of another's track whose stations it runs through (each of
     * [meets]: the merge's station, the first call and the other line's track), named by the shortest way, which keeps to the straight tracks
     * (`RealLineLaying.straightPastTheHost(_:of:in:)`).
     */
    fun straightPastTheHost(
        routes: List<Preference>, stops: List<String>, meets: List<Triple<String, String, Set<TrackEdgeID>>>, allowed: Set<TrackEdgeID>, world: Network,
    ): List<Preference> {
        val out = routes.toMutableList()
        for ((after, call, host) in meets) {
            val a = stops.indexOf(after)
            val b = stops.indexOf(call)
            if (a < 0 || b < 0 || abs(a - b) != 1) continue
            for ((from, to) in listOf(a to b, b to a)) {
                // Standing where it came in from the stop before.
                val standing = out.firstOrNull { it.to == from && it.from == 2 * from - to }?.platform ?: continue
                val leg = out.indexOfFirst { it.from == from && it.to == to && it.tracks.isEmpty() }
                if (leg < 0) continue
                val way = listOf(TrackEdgeDirection.FORWARD, TrackEdgeDirection.BACKWARD).mapNotNull {
                    quadWalk(TrackTraversal(standing.edge, it), out[leg].platform.edge, emptySet(), emptyMap(), allowed, world)
                }.minByOrNull { way -> way.sumOf { world.length(it.edge) ?: 0L } }
                if (way == null || way.none { it.edge in host }) continue
                // No alternates: standing at another platform, it would be sent off the straight tracks to reach it.
                out[leg] = out[leg].copy(tracks = way, alternates = emptyList())
            }
        }
        return out
    }

    fun forLine(
        id: String, platforms: Map<Int, List<TrackPlatform>>, stops: Int, ring: Boolean, runs: List<LineRun>,
        joined: List<Preference>, kokura: Int?, hostPlatforms: List<TrackPlatform>, loopStops: Set<Int> = emptySet(),
        /** Decision 2386: the legs into a stop between the ends that stands on another line's platforms. */
        onHosts: (Int) -> List<Preference> = { emptyList() },
    ): List<Preference> {
        val own = platforms.toMutableMap()
        var onTrack = joined
        val all = kokura?.let { platforms[it] }.orEmpty()
        if (kokura != null && all.size >= 4) {
            if (kokura > 0) {
                val west = sortedSetOf(kokura - 1)
                for (run in runs) if (run.from < kokura && run.to >= kokura && kokura !in run.passes) {
                    (run.from until kokura).lastOrNull { it !in run.passes }?.let(west::add)
                }
                onTrack = joined.filterNot { it.to == kokura && it.from in west }.map {
                    if (it.to == kokura) it.copy(tracks = emptyList(), platform = all[1], alternates = emptyList()) else it
                } + west.map { Preference(it, kokura, platform = all[0], alternates = listOf(all[1])) }
            } else {
                val leaving = joined.firstOrNull { it.to == kokura }?.platform
                val through = all.drop(2).firstOrNull { it != leaving } ?: all[2]
                val sanyo = all.filter { it != through }
                own[kokura] = sanyo
                onTrack = joined.map { p ->
                    if (p.to == kokura) p.copy(alternates = sanyo.filter { it != p.platform }.take(MAXIMUM_ALTERNATES)) else p
                }
            }
        }
        val right = RealLineAcquisitionEngine.keepsRight(id)
        val loops = id == "thsr_sched:THSR" || id == "tra:宜蘭線" || id == "tra:北迴線"
        var routes = if (ring) buildList {
            for ((i, p) in own.toSortedMap()) if (p.size > 1) {
                add(Preference((i + stops - 1) % stops, i, platform = p[if (right) 1 else 0]))
                add(Preference((i + 1) % stops, i, platform = p[if (right) 0 else 1]))
            }
        } else legs(routePreferences(own, stops, right, loops, loopStops), onTrack)
        if (id in RealLineAcquisitionEngine.single) {
            routes = standingAlternates(runs, routes + passingLegs(runs, routes), own, stops)
        }
        val namba = platforms[0].orEmpty()
        if (id == "hanshin:HSN" && namba.size == 8) routes = preferring(routes, 0, namba[0], namba.subList(1, 4))
        val p = platforms[1].orEmpty()
        if (p.size >= 4) routes = routes.map { pref ->
            if (pref.to != 1) return@map pref
            val (primary, others) = when {
                id == "sanyoshinkansen:SYK" && pref.from == 0 -> p[0] to listOf(p[1], p[2])
                id == "tokaidoshinkansen:TK" && pref.from == 0 -> p[0] to listOf(p[2])
                id == "tokaidoshinkansen:TK" && pref.from == 2 -> p[1] to listOf(p[3])
                else -> return@map pref
            }
            pref.copy(
                platform = primary, alternates = others,
                tracks = if (pref.tracks.lastOrNull()?.edge == primary.edge) pref.tracks else emptyList(),
            )
        }
        for (to in 1 until stops - 1) {
            if (platforms[to] == null && routes.none { it.to == to }) routes = routes + onHosts(to)
        }
        if (hostPlatforms.isNotEmpty() && stops > 1 && routes.none { it.to == 0 }) {
            val sorted = hostPlatforms.sortedWith(compareBy({ it.edge }, { it.start }))
            val sources = sortedSetOf(1)
            for (run in runs) if (run.from > 0 && run.to == 0 && 0 !in run.passes) {
                (1..run.from).firstOrNull { it !in run.passes }?.let(sources::add)
            }
            routes = routes + sources.map {
                Preference(it, 0, platform = sorted.first(), alternates = sorted.drop(1).take(MAXIMUM_ALTERNATES))
            }
        }
        return routes
    }
}

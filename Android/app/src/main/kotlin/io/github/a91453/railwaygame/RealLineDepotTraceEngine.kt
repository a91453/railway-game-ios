package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineDepotEngine as D
import io.github.a91453.railwaygame.RealLineDepotEngine.V
import io.github.a91453.railwaygame.RealLineDepotEngine.Path
import io.github.a91453.railwaygame.RealLineDepotEngine.LineNode
import io.github.a91453.railwaygame.RealLineDepotEngine.NodeAt
import io.github.a91453.railwaygame.RealLineDepotEngine.metre
import io.github.a91453.railwaygame.RealLineDepotEngine.gap
import kotlin.math.*

internal object RealLineDepotTraceEngine {
    enum class Level { surface, elevated, tunnel }
    data class Node(val latitude: Double, val longitude: Double, val level: Level)
    data class Berth(val way: Long, val nodes: List<Int>, val turnsBackAt: Int? = null)
    data class SecondaryLead(val root: Long, val nodes: List<Node>, val joinsWay: Long)
    data class Trace(val root: Long, val nodes: List<Node>, val berths: List<Berth>, val secondLead: SecondaryLead? = null,
                     /** Decision 2298: the way the line takes from its end station to the real lead, as indices into [nodes]. */
                     val approachNodes: IntRange = 0 until 0) {
        val secondLeadNodes get() = if (secondLead == null) 0 until 0 else nodes.size-secondLead.nodes.size until nodes.size
        fun with(lead: SecondaryLead) = copy(nodes = nodes+lead.nodes, secondLead = lead)
        /** Decision 2298: this depot with the line's way to its lead; a second lead is added after it. */
        fun withApproach(way: List<Node>) = copy(nodes = nodes+way, approachNodes = nodes.size until nodes.size+way.size)
        val yard: D.Yard get() {
            fun middle(offset: Int): D.Geo {
                val picked = berths.mapNotNull { b -> b.nodes.getOrNull(b.nodes.lastIndex-offset)?.let { nodes[it] } }
                val n = max(1, picked.size)
                return D.Geo(picked.sumOf { it.latitude }/n, picked.sumOf { it.longitude }/n)
            }
            return D.Yard(middle(1), middle(0))
        }
        val paths get() = berths.map { it.nodes }+listOf(secondLeadNodes.toList())
    }
    const val clear = 6*metre
    const val ramp = 100*metre
    const val firstAfter = 20*metre
    const val stride = 60*metre
    const val reach = 10*metre
    const val ofTheGrade = 0.93
    const val overGround = 8*metre
    const val underGround = 10*metre
    const val straight = 0.75*metre
    const val beside = 3*clear
    const val apart = 256.0
    const val ladder = 20*metre
    const val tandemMargin = 4*metre
    const val flush = 0.01*metre
    const val neighbour = apart+2*metre
    const val sampled = 2*metre
    const val crossingClearance = 512.0
    const val crossingMargin = 0.5*metre
    const val crossingTolerance = 0.01*metre
    const val interiorTailLimit = 80*metre
    const val joins = 2*metre
    const val sided = 4*metre
    const val besideAnother = 2*apart
    const val besideFirst = apart+0.75*metre
    const val turn = 0.6
    fun isClear(distance: Double) = distance >= crossingClearance-crossingTolerance
    fun need(length: Long) = length+2*D.margin
    fun smooth(value: Double): Double {
        val t = value.coerceIn(0.0, 1.0)
        return t*t*(3-2*t)
    }
    data class Bearing(val way: Double, val side: Double)
    private fun Path.offset(v: V, s: Double = nearest(v).along) = (v-point(s)).dot(tangent(s).normal)
    fun bearing(real: List<V>, path: Path): Bearing? {
        if (real.size < 2) return null
        val root = path.nearest(real.first()).along
        var run = 0.0
        var way = 0.0
        val sides = mutableListOf<Double>()
        for ((a, b) in real.zipWithNext()) {
            run += (b-a).length
            if (run < 100*metre) continue
            val s = path.nearest(b).along
            if (way == 0.0 && abs(s-root) > 50*metre) way = sign(s-root)
            sides.add(path.offset(b, s))
            if (run > 700*metre) break
        }
        if (way == 0.0 || sides.isEmpty()) return null
        return Bearing(way, if (sides.sorted()[sides.size/2] < 0) -1.0 else 1.0)
    }
    fun crossingSign(point: V, level: Level, path: Path, lineHeight: (Double)->Double, ground: (V)->Double): Int {
        val main = lineHeight(path.nearest(point).along)
        return when (level) {
            Level.surface -> if (isClear(main-ground(point))) -1 else 0
            Level.tunnel -> if (isClear(main-(ground(point)-underGround))) -1 else 0
            Level.elevated -> if (isClear(ground(point)+overGround-main)) 1 else 0
        }
    }
    // Swift's nested optional separates a rejected route from a skipped point.
    data class Placement(val point: V?)
    fun placed(p: V, path: Path, j: Double, way: Double, side: Double, base: Double = 0.0,
               gradeSeparated: Boolean = false, clearedBeside: Boolean = false): Placement? {
        val (s, away) = path.nearest(p)
        val run = way*(s-j)
        val off = side*path.offset(p, s)
        if (away >= beside) return if (run >= firstAfter || clearedBeside) Placement(p) else null
        if (run < firstAfter) return Placement(null)
        if (gradeSeparated && run >= ramp && off <= base+clear) return Placement(p)
        if (off <= base-clear/2) return null
        val clearance = if (clearedBeside && run >= ramp) apart+0.1*metre else clear
        return Placement(path.point(s)+path.tangent(s).normal*(side*max(off, base+clearance*smooth(run/ramp))))
    }
    data class Validated(val j: Double, val way: Double, val side: Double, val gradeSeparatedCrossing: Boolean)
    fun validateSecondaryLead(lead: SecondaryLead, path: Path, real: List<V>, lineHeight: (Double)->Double, ground: (V)->Double): Validated? {
        if (lead.nodes.size != real.size) return null
        val (way, side) = bearing(real, path) ?: return null
        val j = path.nearest(real.first()).along
        var cleared = false
        var separated = false
        var any = false
        for ((i, p) in real.withIndex()) {
            val sign = crossingSign(p, lead.nodes[i].level, path, lineHeight, ground)
            val candidate = placed(p, path, j, way, side, 0.0, sign != 0, cleared) ?: return null
            if (candidate.point == null) {
                if (any) return null
                continue
            }
            any = true
            val near = path.nearest(p)
            if (near.away >= beside) cleared = true
            if (near.away < beside && sign != 0 && side*path.offset(p, near.along) <= -clear/2) separated = true
        }
        return if (any) Validated(j, way, side, separated) else null
    }
    data class Entry(val id: Int, val point: V, val level: Level)
    fun way(berth: Berth, trace: Trace, real: List<V>, from: V, path: Path, j: Double, bearing: Bearing, base: Double = 0.0,
            lineHeight: (Double)->Double, ground: (V)->Double): List<Entry>? {
        val out = mutableListOf<Entry>()
        var behind: Int? = null
        var cleared = false
        for (i in berth.nodes) {
            val level = trace.nodes[i].level
            fun place(v: V) = placed(v, path, j, bearing.way, bearing.side, base, crossingSign(v, level, path, lineHeight, ground) != 0, cleared)
            val candidate = place(real[i]) ?: return null
            val p = candidate.point
            if (p == null) {
                if (out.isNotEmpty()) return null
                behind = i
                continue
            }
            val away = path.nearest(real[i]).away
            if (out.isEmpty() && behind != null && away >= beside) {
                val a = real[behind]
                val step = real[i]-a
                val parts = ceil(step.length/stride).toInt()
                for (k in 1 until parts) {
                    val sample = place(a+step*(k.toDouble()/parts)) ?: return null
                    out.add(Entry(-1000000-behind*1000-k, sample.point ?: continue, level))
                }
            }
            if (away >= beside) cleared = true
            out.add(Entry(i, p, level))
        }
        val first = out.firstOrNull() ?: return null
        val reached = bearing.way*(path.nearest(first.point).along-j)
        val lead = mutableListOf(Entry(-1, from, first.level))
        var run = firstAfter
        while (run < reached-firstAfter) {
            val s = j+bearing.way*run
            val p = path.point(s)+path.tangent(s).normal*(bearing.side*(base+clear*smooth(run/ramp)))
            lead.add(Entry(-1-lead.size, p, first.level))
            run += firstAfter
        }
        return lead+out
    }
    fun lead(trace: Trace): Int {
        val first = trace.berths.firstOrNull()?.nodes ?: return 0
        return trace.berths.minOf { b -> first.zip(b.nodes).takeWhile { it.first == it.second }.size }
    }
    fun runOn(trace: Trace, real: List<V>, end: V, way: V, least: Double): List<V>? {
        val nodes = trace.berths.firstOrNull()?.nodes ?: return null
        if (nodes.size < 2) return null
        val root = real[nodes[0]]
        val onward = (real[nodes[1]]-root).unit
        if ((root-end).dot(way) <= gap) return null
        val approach = trace.approachNodes.map { real[it] }
        if (approach.isNotEmpty()) {
            val points = approach.toMutableList()
            var run = (listOf(end)+approach).zipWithNext().sumOf { (a, b) -> (b-a).length }
            for (node in nodes.take(lead(trace))) {
                if (run >= least || (real[node]-approach.last()).dot(way) <= gap/2) continue
                run += (real[node]-points.last()).length
                points.add(real[node])
            }
            return points.takeIf { run >= least }
        }
        var run = (root-end).length
        val h = 0.4*run
        val points = (1..16).map { D.bezier(end, end+way*h, root-onward*h, root, it/16.0) }.toMutableList()
        for (i in 1 until lead(trace)) {
            if (run >= least) break
            run += (real[nodes[i]]-real[nodes[i-1]]).length
            points.add(real[nodes[i]])
        }
        return points.takeIf { run >= least }
    }
    fun groundSamples(trace: Trace, real: List<V>, step: Double) = buildList {
        val seen = mutableSetOf<Long>()
        for (nodes in trace.paths) for ((a, b) in nodes.zipWithNext()) if (seen.add(a*1000003L+b)) {
            val delta = real[b]-real[a]
            val n = max(1, (delta.length/step).toInt())
            for (k in 0..n) add((real[a]+delta*(k.toDouble()/n)).plan)
        }
    }

    data class SecondTurnout(val along: Double, val way: Double, val onFirst: Boolean, val crossover: Pair<Double, Double>?) {
        val marks get() = listOf(along)+crossover?.toList().orEmpty()
        val reach get() = (marks.min()-gap)..(marks.max()+gap)
        fun track(node: (Double, Boolean)->LineNode?): SecondTrack? {
            val leaves = node(along, onFirst) ?: return null
            val cross = crossover ?: return SecondTrack(this, leaves, null)
            val near = node(cross.first, onFirst) ?: return null
            val far = node(cross.second, !onFirst) ?: return null
            return SecondTrack(this, leaves, near to far)
        }
    }
    data class SecondTrack(val turnout: SecondTurnout, val leaves: LineNode, val crossover: Pair<LineNode, LineNode>?)
    fun secondTurnout(trace: Trace, real: List<V>, path: Path, first: Pair<Double, Boolean>, ramp: Double,
                      stations: List<ClosedFloatingPointRange<Double>>, isDouble: (ClosedFloatingPointRange<Double>)->Boolean,
                      isClear: (ClosedFloatingPointRange<Double>)->Boolean): SecondTurnout? {
        val nodes = trace.secondLeadNodes.map { real[it] }
        val bearing = bearing(nodes, path) ?: return null
        val primary = bearing(trace.berths.firstOrNull()?.nodes?.map { real[it] } ?: return null, path) ?: return null
        var along = path.nearest(nodes.first()).along
        val s = first.first
        if (bearing.way == primary.way && stations.any { it.start <= max(s, along) && it.endInclusive >= min(s, along) }) return null
        if (!isDouble((along-gap)..(along+gap))) return SecondTurnout(along, bearing.way, true, null).takeIf { isClear(it.reach) }
        val lead = Path(nodes)
        val side = (0..(lead.length/sampled).toInt()).asSequence().map { path.offset(lead.point(it*sampled)) }
            .find { it !in (-D.spacing-sided)..sided }
        val onFirst = (side ?: bearing.side) > 0
        if (abs(along-s) < gap) {
            if (onFirst == first.second) return null
            along = s
        }
        if (bearing.way == primary.way && abs(along-s) < 2*gap) {
            val t = SecondTurnout(along, bearing.way, onFirst, null)
            if (along == s) return t
            val r = if (along > s) max(t.reach.start, s+gap+metre)..t.reach.endInclusive
                else t.reach.start..min(t.reach.endInclusive, s-gap-metre)
            return t.takeIf { isClear(r) }
        }
        val near = along-bearing.way*gap
        return SecondTurnout(along, bearing.way, onFirst, near to near-bearing.way*ramp).takeIf { isDouble(it.reach) && isClear(it.reach) }
    }

    data class Foul(val piece: Int, val at: V, val height: Double, val other: Double)
    data class Hold(val piece: Int, val at: V, val other: Double, val over: Boolean)
    data class Edge(val id: Long, val points: List<D.Coordinate>)
    class OtherTracks(edges: List<Edge>, real: List<V>, besides: Set<Long> = emptySet()) {
        private val bits = buildList {
            if (real.isEmpty()) return@buildList
            val reach = 60*metre
            val left = real.minOf { it.x }-reach
            val right = real.maxOf { it.x }+reach
            val top = real.minOf { it.y }-reach
            val bottom = real.maxOf { it.y }+reach
            for (edge in edges) if (edge.id !in besides) {
                for ((a, b) in edge.points.zipWithNext()) {
                    if (max(a.plan.x, b.plan.x) >= left && min(a.plan.x, b.plan.x) <= right &&
                        max(a.plan.y, b.plan.y) >= top && min(a.plan.y, b.plan.y) <= bottom) add(a to b)
                }
            }
        }
        val isEmpty get() = bits.isEmpty()
        fun fouls(pieces: List<D.Piece>, geometry: (D.Coordinate, D.Coordinate, D.Curve?)->List<D.Coordinate>) = buildList {
            if (isEmpty) return@buildList
            for ((number, p) in pieces.withIndex()) for ((i, c) in p.curves.withIndex()) {
                val points = geometry(p.nodes[i], p.nodes[i+1], c)
                if (points.isEmpty()) continue
                val left = points.minOf { it.plan.x }
                val right = points.maxOf { it.plan.x }
                val top = points.minOf { it.plan.y }
                val bottom = points.maxOf { it.plan.y }
                val near = bits.filter { (x, y) ->
                    max(x.plan.x, y.plan.x) >= left && min(x.plan.x, y.plan.x) <= right &&
                        max(x.plan.y, y.plan.y) >= top && min(x.plan.y, y.plan.y) <= bottom
                }
                for ((a, b) in points.zipWithNext()) for ((x, y) in near) {
                    val step = b.plan-a.plan
                    val other = y.plan-x.plan
                    val between = x.plan-a.plan
                    val turn = step.cross(other)
                    if (turn == 0.0) continue
                    val t = between.cross(other)/turn
                    val u = between.cross(step)/turn
                    if (t !in 0.0..1.0 || u !in 0.0..1.0) continue
                    val height = a.z+(b.z-a.z)*t
                    val its = x.z+(y.z-x.z)*u
                    if (!isClear(abs(height-its))) add(Foul(number, a.plan+step*t, height, its))
                }
            }
        }
    }

    private class Route(var entries: List<Entry>) {
        var points = entries.map { it.point }
        var run = D.distances(points)
        val end get() = run.last()
        fun point(s: Double) = D.interpolate(points, run, s)
        fun tangent(s: Double, low: Double) = (point(min(end, s+reach))-point(max(low, s-reach))).unit
        fun shared(other: Route): Int {
            var i = 0
            while (i < min(entries.size, other.entries.size) && entries[i].id == other.entries[i].id) i++
            return i
        }
        fun trim(s: Double) {
            val last = entries.last().copy(point = point(s))
            val n = run.count { it < s-1 }
            entries = entries.take(n)+last
            points = points.take(n)+last.point
            run = run.take(n)+s
        }
        fun nearest(v: V, start: Int = 0): D.Near {
            var best = D.Near(0.0, Double.POSITIVE_INFINITY)
            for (i in start until points.lastIndex) {
                val step = points[i+1]-points[i]
                val span = step.length
                if (span <= 0) continue
                val t = ((v-points[i]).dot(step)/(span*span)).coerceIn(0.0, 1.0)
                val away = (points[i]+step*t-v).length
                if (away < best.away) best = D.Near(run[i]+t*span, away)
            }
            return best
        }
        fun marks(chosen: List<Double>, index: MutableList<Int> = mutableListOf()): MutableList<Double> {
            val marks = mutableListOf<Double>()
            for ((a, b) in chosen.zipWithNext()) {
                index.add(marks.size)
                var turned = 0.0
                var before: V? = null
                for (i in 1..run.lastIndex) if (run[i] > a && run[i-1] < b) {
                    val way = (points[i]-points[i-1]).unit
                    if (before != null) turned += sqrt(2*max(0.0, 1-before.dot(way)))
                    before = way
                }
                val most = max(1, ((b-a)/gap).toInt())
                val parts = maxOf(1, ceil((b-a)/stride).toInt(), min(most, ceil(turned/turn).toInt()))
                for (i in 0 until parts) marks.add(a+(b-a)*i/parts)
            }
            index.add(marks.size)
            return marks
        }
    }

    private data class Basis(val side: Double, val base: Double)
    private data class Bound(var index: Int, val s: Double, val sign: Int, val limit: Double)
    private data class Profile(val heights: List<Pair<Double, Double>>, val pins: List<Double>) {
        fun height(s: Double): Long {
            val i = heights.indexOfFirst { it.first > s }
            if (i <= 0) return D.rounded(heights.last().second)
            val (a, h) = heights[i-1]
            val (b, k) = heights[i]
            return D.rounded(h+(k-h)*(s-a)/(b-a))
        }
    }

    private class Terrain(val path: Path, val lineHeight: (Double)->Double, val ground: (V)->Double, val g: Double) {
        fun wanted(e: Entry): Double {
            val h = ground(e.point)
            return when (e.level) {
                Level.surface -> h
                Level.tunnel -> h-underGround
                Level.elevated -> {
                    val near = path.nearest(e.point)
                    val bridge = h+overGround
                    if (near.away < beside && !isClear(bridge-lineHeight(near.along))) lineHeight(near.along) else bridge
                }
            }
        }

        // Intersect the grade envelopes from both ends with each crossing bound.
        fun climb(route: Route, root: Double, yard: Double, throat: Double, basis: Basis?, holds: List<Hold>,
                  beside: Double = clear): Profile? {
            val before = route.run.zip(route.entries).filter { it.first < throat }.toMutableList()
            val bounds = mutableListOf<Bound>()
            val pins = mutableListOf<Double>()
            val clearance = crossingClearance+crossingMargin
            if (basis != null && before.isNotEmpty()) {
                val lowEnv = (if (basis.base > 0) 0.0 else -D.spacing)-clear
                val highEnv = basis.base+beside
                val offsets = before.map { basis.side*path.offset(it.second.point) }
                fun inSpan(i: Int) = before[i].first >= ramp && offsets[i] in lowEnv..highEnv
                fun crosses(i: Int): Boolean {
                    if (i+1 >= before.size || before[i+1].first < ramp) return false
                    val lo = min(offsets[i], offsets[i+1])
                    return lo <= highEnv && max(offsets[i], offsets[i+1]) >= lowEnv && lo <= basis.base-clear/2
                }
                var i = 0
                while (i < before.size) {
                    if (!inSpan(i) && !crosses(i)) {
                        i++
                        continue
                    }
                    var start = i
                    var end = i
                    while (end < before.lastIndex && (inSpan(end+1) || crosses(end))) end++
                    if (start > 0 && crosses(start-1)) start--
                    if (end < before.lastIndex && crosses(end)) end++
                    val signs = (start..end).filter { offsets[it] <= basis.base-clear/2 }.map {
                        val e = before[it].second
                        crossingSign(e.point, e.level, path, lineHeight, ground)
                    }
                    if (signs.isNotEmpty()) {
                        val sign = signs.first()
                        if (sign == 0 || signs.any { it != sign }) return null
                        if (start > 0 && inSpan(start)) start--
                        if (end < before.lastIndex && inSpan(end)) end++
                        val main = (start..end).map { lineHeight(path.nearest(before[it].second.point).along) }
                        val limit = if (sign < 0) main.min()-clearance else main.max()+clearance
                        for (k in start..end) bounds.add(Bound(k, before[k].first, sign, limit))
                        val a = before[start].first
                        val b = max(before[end].first, a+gap)
                        if (a > gap && a < throat-gap) pins.add(a)
                        if (b > a+gap-1 && b < throat-gap) pins.add(b)
                    }
                    i = end+1
                }
            }
            for (hold in holds) {
                val s = route.nearest(hold.at).along
                if (before.isEmpty() || s >= throat) return null
                val next = before.indexOfFirst { it.first > s }.let { if (it < 0) before.size else it }
                val reach = gap/2+metre
                val low = max(gap, s-reach)
                val high = min(throat-gap, max(low+gap, s+reach))
                val sign = if (hold.over) 1 else -1
                for (at in listOf(low, high)) {
                    val entry = Entry(Int.MIN_VALUE, hold.at, before[min(next, before.lastIndex)].second.level)
                    val i = before.indexOfFirst { it.first >= at }.let { if (it < 0) before.size else it }
                    before.add(i, at to entry)
                    for (bound in bounds) if (bound.index >= i) bound.index++
                    bounds.add(Bound(i, at, sign, hold.other+sign*clearance))
                    pins.add(at)
                }
            }
            val asked = before.map { wanted(it.second) }.toMutableList()
            for ((i, _, sign, limit) in bounds) asked[i] = if (sign < 0) min(asked[i], limit) else max(asked[i], limit)
            val profile = before.mapIndexed { i, (s, _) ->
                val under = before.indices.maxOf { asked[it]-g*abs(before[it].first-s) }
                val over = before.indices.minOf { asked[it]+g*abs(before[it].first-s) }
                var low = max(root-g*s, yard-g*(throat-s))
                var high = min(root+g*s, yard+g*(throat-s))
                for ((_, at, sign, limit) in bounds) {
                    if (sign < 0) high = min(high, limit+g*abs(s-at)) else low = max(low, limit-g*abs(s-at))
                }
                if (low > high+1) return null
                s to if (i == 0) root else min(high, max(low, (under+over)/2))
            }
            for ((_, at, sign, limit) in bounds) {
                if (sign < 0 && yard > limit+g*(throat-at)+1 || sign > 0 && yard < limit-g*(throat-at)-1) return null
            }
            return Profile(profile+listOf(throat to yard), pins)
        }
    }

    // Earlier berths own shared nodes. The first longest prefix wins ties.
    private class Branches(val routes: List<Route>, trace: Trace, val length: Long) {
        val keys = routes.indices
        val parent = IntArray(routes.size)
        val split = DoubleArray(routes.size)
        val backward = trace.berths.map { it.turnsBackAt != null }
        val need = need(length)
        val lastSwitch = DoubleArray(routes.size)
        val tandemFrom = arrayOfNulls<Double>(routes.size)
        val tandemEnd = DoubleArray(routes.size)
        val throatAt get() = split.drop(1).minOrNull() ?: 0.0
        fun leavesBackwards(k: Int) = k > 0 && backward[k] && !backward[parent[k]]
        fun ownPart(j: Int, k: Int) = if (backward[k] && !backward[j]) 0 else max(0, routes[j].shared(routes[k])-1)
        fun others(k: Int) = keys.filter { it != k }.flatMap { routes[it].points.drop(ownPart(it, k)).zipWithNext() }

        fun prepare(trace: Trace, tandem: Boolean): Boolean {
            for ((k, r) in routes.withIndex()) {
                if (k > 0) {
                    val best = (0 until k).maxBy { routes[it].shared(r) }
                    val n = routes[best].shared(r)
                    if (n == 0 || n == r.entries.size) return false
                    parent[k] = best
                    split[k] = r.run[n-1]
                }
                val b = trace.berths[k]
                val i = b.turnsBackAt ?: continue
                if (k == 0 || i !in b.nodes.indices || leavesBackwards(k) &&
                    r.entries[r.shared(routes[parent[k]])-1].id != b.nodes[i]) return false
            }
            val margin = apart+0.5*metre
            for ((k, r) in routes.withIndex()) {
                lastSwitch[k] = max(split[k], keys.filter { it > k && parent[it] == k }.maxOfOrNull { split[it] } ?: 0.0)
                val others = others(k)
                fun clear(v: V) = others.none { (a, b) -> v.distance(a, b) < margin }
                if (clear(r.points.last())) continue
                val floor = max(r.end-interiorTailLimit, lastSwitch[k]+need+1)
                var s = r.end-sampled
                while (s >= floor) {
                    if (clear(r.point(s))) {
                        val index = r.run.indices.find { m ->
                            m > 0 && r.run[m] < s && r.run[m] >= max(floor, s-gap) &&
                                r.points[m].distance(r.points[m-1], r.point(s)) > flush && clear(r.points[m])
                        }
                        r.trim(if (index == null) s else r.run[index])
                        break
                    }
                    s -= sampled
                }
            }
            for ((k, r) in routes.withIndex()) {
                if (r.end-need <= split[k]) return false
                tandemEnd[k] = r.end
            }
            if (tandem) fitTandem()
            return true
        }

        fun fits(k: Int, s: Double): Boolean {
            val end = routes[k].end
            return if (tandemEnd[k] < end) s <= tandemEnd[k]-length-tandemMargin else s < end-need+D.margin
        }
        private fun node(k: Int) = tandemFrom[k]?.let { max(lastSwitch[k]+gap, it-tandemMargin) } ?: (routes[k].end-need)
        private fun fitTandem() {
            for ((k, r) in routes.withIndex()) {
                val others = others(k)
                fun near(v: V) = others.any { (a, b) -> v.distance(a, b) < apart+2*flush }
                fun clearBack(cap: Double): Double {
                    val far = r.point(cap)
                    if (near(far)) return cap
                    var s = cap
                    while (s-sampled >= 0) {
                        val lead = s-sampled-tandemMargin
                        val chord = r.point(max(0.0, lead))
                        if (near(r.point(s-sampled)) || near(chord) || r.run.indices.any {
                                r.run[it] > lead && r.run[it] < cap && r.points[it].distance(chord, far) > flush
                            }) break
                        s -= sampled
                    }
                    return s
                }
                val minFrom = max(lastSwitch[k]+gap+tandemMargin, throatAt)
                var from = max(clearBack(r.end), minFrom)
                var best = max(0.0, r.end-from)
                for (s in r.run) if (s < r.end && r.end-s <= interiorTailLimit) {
                    val cap = min(s, r.end-gap-2*metre)
                    if (cap-minFrom <= best || cap-minFrom < length+tandemMargin) continue
                    val start = max(clearBack(cap), minFrom)
                    val span = cap-start
                    if (span > best && span >= length+tandemMargin) {
                        best = span
                        from = start
                        tandemEnd[k] = cap
                    }
                }
                if (fits(k, from)) tandemFrom[k] = from else tandemEnd[k] = r.end
            }
            repeat(8) {
                var moved = false
                for ((k, r) in routes.withIndex()) {
                    var from = tandemFrom[k] ?: continue
                    for ((j, other) in routes.withIndex()) if (j != k) {
                        val start = ownPart(j, k)
                        var near = other.nearest(r.point(from), start)
                        if (near.away >= neighbour || near.along >= node(j)) continue
                        val seg = (0 until other.run.lastIndex).find { near.along in other.run[it]..other.run[it+1] }
                        if (near.away >= apart+metre && seg != null && other.run[seg+1]-other.run[seg] >= stride) continue
                        val cap = min(tandemEnd[k], from+(node(j)-near.along))
                        while (from < cap && near.away < neighbour && near.along < node(j)) {
                            from = min(cap, from+sampled)
                            near = other.nearest(r.point(from), start)
                        }
                    }
                    if (from == tandemFrom[k]) continue
                    moved = true
                    if (fits(k, from)) tandemFrom[k] = from else {
                        tandemFrom[k] = null
                        tandemEnd[k] = r.end
                    }
                }
                if (!moved) return
            }
        }
    }

    private data class Joint(val berth: Int, val s: Double, val onward: Boolean, val atEnd: Boolean)
    private data class Laid(val s: Double, val at: NodeAt, val point: V, val tangent: V)
    private fun joint(branches: Branches, nodes: List<V>): Joint? {
        if (nodes.size < 2) return null
        val last = nodes.last()
        val arriving = last-nodes[nodes.lastIndex-1]
        var best = joins
        var result: Joint? = null
        for ((k, r) in branches.routes.withIndex()) for (i in 0 until r.points.lastIndex) {
            if (r.run[i+1] <= branches.split[k]) continue
            val a = r.points[i]
            val step = r.points[i+1]-a
            val span = step.length
            if (span <= 0) continue
            val t = ((last-a).dot(step)/(span*span)).coerceIn(0.0, 1.0)
            val away = (a+step*t-last).length
            if (away < best-flush) {
                best = away
                val s = r.run[i]+t*span
                val onward = arriving.dot(step) > 0
                result = Joint(k, s, onward, !onward && r.end-s < joins)
            }
        }
        return result
    }

    fun lay(site: D.Site, trace: Trace, real: List<V>, path: Path, j: Double, from: LineNode, lineHeight: (Double)->Double,
            first: Int, length: Long, survey: D.Survey, geometry: (D.Coordinate, D.Coordinate, D.Curve?)->List<D.Coordinate> = D::samples,
            grade: Double = D.grade, beyond: Boolean = false, tandem: Boolean = false, second: SecondTrack? = null,
            others: OtherTracks? = null): D.Layout? {
        val terrain = Terrain(path, lineHeight, survey.ground, min(D.grade, grade)*ofTheGrade)
        fun level(p: V): Level {
            var best = Double.POSITIVE_INFINITY
            var level = Level.surface
            for (nodes in trace.paths) for ((a, b) in nodes.zipWithNext()) {
                val away = p.distance(real[a], real[b])
                if (away < best) {
                    best = away
                    level = trace.nodes[b].level
                }
            }
            return level
        }
        fun clear(holds: List<Hold>, tries: Int, track: SecondTrack?): D.Layout? {
            val depot = build(site, trace, real, terrain, j, from, first, length, survey, geometry, beyond, tandem, track, holds) ?: return null
            val fouls = others?.fouls(depot.pieces, geometry).orEmpty()
            if (fouls.isEmpty()) return depot
            if (tries == 0) return null
            for (asItIs in listOf(true, false)) {
                val more = fouls.map { f ->
                    val over = when (level(f.at)) {
                        Level.elevated -> true
                        Level.tunnel -> false
                        Level.surface -> f.height >= f.other
                    }
                    Hold(f.piece, f.at, f.other, over == asItIs)
                }
                clear(holds+more, tries-1, track)?.let { return it }
            }
            return null
        }
        return clear(emptyList(), 2, second) ?: if (second != null) clear(emptyList(), 2, null) else null
    }

    private fun build(site: D.Site, trace: Trace, real: List<V>, terrain: Terrain, j: Double, from: LineNode,
                      first: Int, length: Long, survey: D.Survey, geometry: (D.Coordinate, D.Coordinate, D.Curve?)->List<D.Coordinate>,
                      beyond: Boolean, tandem: Boolean, second: SecondTrack?, holds: List<Hold>): D.Layout? {
        val path = terrain.path
        val lead = trace.berths.firstOrNull()?.nodes?.map { real[it] } ?: return null
        val routes: List<Route>
        val leaving: V
        val basis: Basis?
        val secondary = trace.secondLeadNodes.map { real[it] }
        if (beyond) {
            val taken = (0 until lead(trace)).minByOrNull { (lead[it]-from.point).length } ?: return null
            if ((lead[taken]-from.point).length >= 2*metre) return null
            routes = trace.berths.map { b -> Route(b.nodes.drop(taken).mapIndexed { i, n ->
                Entry(n, if (i == 0) from.point else real[n], trace.nodes[n].level)
            }) }
            leaving = from.way
            basis = null
        } else {
            val bearing = bearing(lead, path) ?: return null
            val off = bearing.side*path.offset(from.point, j)
            basis = Basis(bearing.side, if (off > metre) off else 0.0)
            routes = trace.berths.map {
                Route(way(it, trace, real, from.point, path, j, bearing, basis.base, terrain.lineHeight, survey.ground) ?: return null)
            }
            if (trace.secondLead != null && validateSecondaryLead(trace.secondLead, path, secondary, terrain.lineHeight, survey.ground) == null) return null
            leaving = from.way*bearing.way
        }
        if (routes.any { it.points.size < 2 }) return null
        val branches = Branches(routes, trace, length)
        if (!branches.prepare(trace, tandem)) return null
        val joint = if (second == null) null else if (beyond) return null else joint(branches, secondary) ?: return null
        val count = routes.size
        val need = branches.need
        val throat = if (count > 1) branches.throatAt else branches.tandemFrom[0]?.let { max(gap, it-tandemMargin) } ?: (routes[0].end-need)
        val stood = routes.flatMap { r -> listOf(r.end-need, r.end-need/2, r.end).map {
            terrain.wanted(r.entries.last().copy(point = r.point(it)))
        } }.sorted()
        val yard = stood[stood.size/2]
        if (abs(from.height-yard) > terrain.g*throat || holds.any { it.piece != 0 && (second == null || it.piece != count) }) return null
        val profile = terrain.climb(routes[0], from.height.toDouble(), yard, throat, basis, holds.filter { it.piece == 0 }) ?: return null
        val pieces = mutableListOf<D.Piece>()
        val platforms = mutableListOf<D.PieceAt>()
        val lengths = mutableListOf<Long>()
        val attached = arrayOfNulls<Laid>(count)
        attached[0] = Laid(0.0, from.at, from.point, leaving)
        var centre = V(0.0, 0.0)
        var joined: LineNode? = null
        val split = branches.split
        for ((k, r) in routes.withIndex()) {
            val start = attached[k] ?: return null
            var berthFrom = r.end-need
            val children = routes.indices.filter { it > k && branches.parent[it] == k }.sortedBy { split[it] }
            val chosen = mutableListOf(start.s)
            if (k == 0) {
                val firstChild = children.firstOrNull()?.let { split[it] } ?: berthFrom
                for (pin in profile.pins.sorted()) if (pin-chosen.last() >= gap && firstChild-pin >= gap) chosen.add(pin)
            }
            val leaves = mutableMapOf<Int, Int>()
            for (child in children) {
                if (split[child]-chosen.last() >= (if (tandem) ladder else gap)) chosen.add(split[child])
                if (branches.leavesBackwards(child) && split[child]-chosen.last() > metre) return null
                leaves[child] = chosen.lastIndex
            }
            var joinedAt: Int? = null
            if (joint != null && joint.berth == k && !joint.atEnd) {
                val near = (1..chosen.lastIndex).minByOrNull { abs(chosen[it]-joint.s) }
                if (near != null && abs(chosen[near]-joint.s) < gap) joinedAt = near else {
                    val place = chosen.count { it <= joint.s }
                    if (place == 0 || joint.s-chosen[place-1] < gap || joint.s > berthFrom-gap) return null
                    chosen.add(place, joint.s)
                    for ((child, n) in leaves) if (n >= place) leaves[child] = n+1
                    joinedAt = place
                }
            }
            val last = chosen.last()
            if (last > berthFrom+1) return null
            val platformFrom = branches.tandemFrom[k]?.let { maxOf(it, last+gap+tandemMargin, throat) }?.takeIf { branches.fits(k, it) }
            val tandemBerth = platformFrom?.let { max(last+gap, it-tandemMargin) }
            if (berthFrom-last >= gap) chosen.add(berthFrom)
            val index = mutableListOf<Int>()
            val marks = r.marks(chosen, index)
            marks.add(chosen.last())
            var berthAt = index.last()
            val interior = tandemBerth != null && branches.tandemEnd[k] < r.end
            if (tandemBerth != null) {
                marks.removeAll { it > last && it >= tandemBerth-gap }
                if (tandemBerth-marks.last() >= gap) marks.add(tandemBerth)
                berthAt = marks.lastIndex
                berthFrom = marks.last()
            }
            if (interior) marks.add(branches.tandemEnd[k])
            marks.add(r.end)
            val number = first+pieces.size
            val straightIndex = if (interior) marks.lastIndex-1 else marks.lastIndex
            val target = marks[straightIndex]
            val a = if (berthAt == 0) start.point else r.point(marks[berthAt])
            val b = r.point(target)
            val chord = (b-a).unit
            val isStraight = berthAt > 0 && r.run.indices.none {
                r.run[it] > marks[berthAt] && r.run[it] < target && r.points[it].distance(a, b) > straight
            }
            val laid = marks.mapIndexed { n, s ->
                if (n == 0) start else Laid(s, NodeAt(number, n), r.point(s),
                    if ((n == berthAt || n == straightIndex) && isStraight) chord else r.tangent(s, start.s))
            }
            for ((child, node) in leaves) {
                val at = laid[index[node]]
                attached[child] = if (branches.leavesBackwards(child)) at.copy(tangent = -at.tangent) else at
            }
            val curves = laid.zipWithNext().mapIndexed { n, (x, y) ->
                if (n == berthAt && isStraight) null else D.cubic(x.point, x.tangent, y.point, y.tangent, (y.point-x.point).length/3)
            }
            val built = survey.piece(laid.mapIndexed { n, v ->
                D.coordinate(v.point, if (n == 0 && k == 0) from.height else if (v.s >= throat) D.rounded(yard) else profile.height(v.s))
            }, curves, start.at)
            val distance = built.distances[berthAt]
            if (platformFrom != null) {
                val at = distance+(platformFrom-marks[berthAt])
                platforms.add(D.PieceAt(number, at))
                lengths.add(max(length, floor(built.distances[straightIndex]-tandemMargin-at).toLong()))
            } else {
                platforms.add(D.PieceAt(number, distance+(berthFrom-marks[berthAt])+D.margin))
                lengths.add(length)
            }
            centre += r.point(if (interior) (marks[berthAt]+target)/2 else r.end-need/2)
            pieces.add(built)
            if (joint != null && joint.berth == k) {
                val n = joinedAt?.let { index[it] } ?: laid.lastIndex
                joined = LineNode(laid[n].at, built.nodes[n].plan, built.nodes[n].z, if (joint.onward) laid[n].tangent else -laid[n].tangent)
            }
        }
        if (second != null) {
            pieces.addAll(secondaryPieces(second, joined ?: return null, trace, real, terrain, holds.filter { it.piece == count },
                pieces.first(), survey, geometry) ?: return null)
        }
        return D.Layout(pieces, D.Depot(site.name(survey.text), (centre*(1.0/count)).plan, platforms, length, if (tandem) lengths else null))
    }

    private fun secondaryPieces(second: SecondTrack, joined: LineNode, trace: Trace, real: List<V>, terrain: Terrain,
                                holds: List<Hold>, first: D.Piece, survey: D.Survey,
                                geometry: (D.Coordinate, D.Coordinate, D.Curve?)->List<D.Coordinate>): List<D.Piece>? {
        val nodes = trace.secondLeadNodes.toList()
        val path = terrain.path
        val bearing = bearing(nodes.map { real[it] }, path) ?: return null
        val leaves = second.leaves
        val turnout = second.turnout
        val off = bearing.side*path.offset(leaves.point, turnout.along)
        val base = if (off > metre) off else 0.0
        val entries = way(Berth(0, nodes), trace, real, leaves.point, path, turnout.along, bearing, base,
            terrain.lineHeight, survey.ground)?.toMutableList() ?: return null
        val last = entries.removeAt(entries.lastIndex)
        val index = entries.indexOfFirst { it.id >= 0 }
        if (index > 1) {
            val start = entries[0].point
            val out = entries[index].point-start
            for (n in 1 until index) {
                val p = entries[n].point
                val straight = start+out*((p-start).dot(out)/out.dot(out))
                if (bearing.side*path.offset(straight) > bearing.side*path.offset(p)) entries[n] = entries[n].copy(point = straight)
            }
        }
        while (entries.size > 1 && (joined.point-entries.last().point).dot(joined.way) < gap/2) entries.removeAt(entries.lastIndex)
        val r = Route(entries+last.copy(point = joined.point))
        val length = r.end
        if (length < gap || abs(leaves.height-joined.height) > terrain.g*length+1) return null
        val profile = terrain.climb(r, leaves.height.toDouble(), joined.height.toDouble(), length,
            Basis(bearing.side, base), holds, clear-crossingMargin) ?: return null
        val chosen = mutableListOf(0.0)
        for (pin in profile.pins.sorted()) if (pin-chosen.last() >= gap && length-pin >= gap) chosen.add(pin)
        for (node in first.nodes.drop(1)) {
            val s = r.nearest(node.plan).along
            if ((r.point(s)-node.plan).length < besideAnother && length-s >= gap && chosen.all { abs(it-s) >= gap })
                chosen.add(chosen.count { it <= s }, s)
        }
        chosen.add(length)
        val firstLead = first.curves.flatMapIndexed { i, c -> geometry(first.nodes[i], first.nodes[i+1], c).map { it.plan } }
            .zipWithNext().filter { it.first != it.second }
        fun besideFirst(at: V, way: V): Pair<V, V> {
            val near = firstLead.map { (a, b) -> (a+(b-a)*at.fraction(a, b)) to (b-a).unit }
                .minByOrNull { (it.first-at).length } ?: return at to way
            val (foot, direction) = near
            if ((at-foot).length >= besideFirst) return at to way
            val side = if ((at-foot).dot(direction.normal) < 0) -1.0 else 1.0
            return (foot+direction.normal*(side*besideFirst)) to if (direction.dot(way) < 0) -direction else direction
        }
        val laid = r.marks(chosen).map { s ->
            if (s <= 0 || profile.heights.indexOfFirst { it.first > s } <= 0) leaves.copy(way = leaves.way*bearing.way)
            else {
                val (at, way) = besideFirst(r.point(s), r.tangent(s, 0.0))
                LineNode(leaves.at, at, profile.height(s), way)
            }
        }+joined
        val pieces = mutableListOf(survey.piece(laid.map { D.coordinate(it.point, it.height) }, laid.zipWithNext { a, b ->
            D.cubic(a.point, a.way, b.point, b.way, (b.point-a.point).length/3)
        }, leaves.at, joined.at))
        second.crossover?.let { (near, far) ->
            pieces.add(survey.piece(listOf(D.coordinate(near.point, near.height), D.coordinate(far.point, far.height)),
                listOf(D.cubic(near.point, near.way*(-turnout.way), far.point, far.way*(-turnout.way), (far.point-near.point).length/3)),
                near.at, far.at))
        }
        return pieces
    }
}

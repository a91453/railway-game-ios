package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineAcquisitionEngine as Engine
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.RealBranchLine

/** Search order is observable. A failed fallback must preserve the original refusal. */
internal object RealLineAcquisitionOffers {
    data class Runs(val stops: List<String>, val ring: Boolean = false)
    data class Sale(
        val lines: List<RealBranchLine>, val partlyOnTheMap: List<RealBranchLine>, val bought: Boolean,
        val bundles: List<List<RealBranchLine>>,
    ) {
        fun buyableRealLine(name: String, system: String = "tra_sched") = lines.firstOrNull {
            it.system == system && name in it.stops.drop(if (it.paysForFirstStop) 0 else 1)
        }
    }

    private val names = sortedMapOf(
        "PINGXI" to ("Pingxi Line" to "平溪線"), "JIJI" to ("Jiji Line" to "集集線"),
        "NEIWAN" to ("Neiwan Line" to "內灣線"), "SHENAO" to ("Shenao Line" to "深澳線"),
        "LIUJIA" to ("Liujia Line" to "六家線"), "SHALUN" to ("Shalun Line" to "沙崙線"),
        "宜蘭線" to ("Yilan Line" to "宜蘭線"), "北迴線" to ("North-Link Line" to "北迴線"),
        "臺東線" to ("Taitung Line" to "臺東線"), "南迴線" to ("South-Link Line" to "南迴線"),
        "屏東線" to ("Pingtung Line" to "屏東線"),
    )

    private fun group(line: RealBranchLine) = when (line.id) {
        "sanyoshinkansen:SYK", "tokaidoshinkansen:TK" -> "kansaiShinkansen"
        "jrwest:R", "jrwest:S", "jrwest:HRK" -> "kansaiHanwaAirport"
        "hanshin:HS", "hanshin:HSN", "kintetsu:A" -> "hanshinKintetsu"
        "fksubway:N", "hkmtr:DRL", "jrkyushu:HH", "jrwest:O", "krtc:KO", "krtc:KR", "trtc:Y" -> line.id
        else -> if (line.isTRATrunkLine) line.id else line.system
    }

    fun workOutRealLineSale(
        branchRuns: Map<String, Runs>, metroRuns: Map<String, Runs>, owned: Set<String>, highSpeedRail: Boolean,
        onMap: (String, String) -> Boolean, junctionDistance: (String, String, String) -> Double? = { _, _, _ -> null },
    ): Sale {
        val lines = names.mapNotNull { (key, name) ->
            branchRuns[key]?.let { RealBranchLine(key, name.first, name.second, it.stops) }
        }.toMutableList()
        val whole = lines.toMutableList()
        var bought = false
        for (rail in Engine.urbanLines + Engine.overseasLines) {
            val id = Engine.dataSystem(rail.system) + ":" + rail.network
            fun holds(runs: Runs) = runs.stops.all { onMap(rail.system, it) }
            val shortOnly = id == "kyushushinkansen:KS2"
            fun onSale(): RealBranchLine? {
                if (!highSpeedRail && id in Engine.blockSectionsOnly) return null
                if (shortOnly && metroRuns["kyushushinkansen:KS"]?.let(::holds) != false) return null
                val after = rail.shares?.takeIf { host ->
                    val first = metroRuns[id]?.stops?.firstOrNull()
                    host in owned && ("$id after $host" in metroRuns || first == null ||
                        (junctionDistance(host, rail.system, first) ?: 0.0) <= 450 * Engine.METRE)
                }
                val shared = after?.let { metroRuns["$id after $it"] }
                val runs = shared ?: metroRuns[id] ?: return null
                if (shared == null && !holds(runs)) {
                    val prefix = "$id to "
                    for (key in metroRuns.keys.filter { it.startsWith(prefix) }.sorted()) {
                        val short = metroRuns.getValue(key)
                        if (holds(short)) return rail.line(short.stops, after, short.ring, key.removePrefix(prefix))
                    }
                }
                return rail.line(runs.stops, after, runs.ring)
            }
            val sale = onSale()
            if (sale?.endsAt != null) whole.add(sale)
            else if (sale != null || !shortOnly) metroRuns[id]?.let { whole.add(rail.line(it.stops)) }
            if (sale != null) lines.add(sale) else if (id in owned) bought = true
        }
        val available = mutableListOf<RealBranchLine>()
        val partial = mutableListOf<RealBranchLine>()
        for (line in lines) {
            if (line.id in owned) {
                bought = true
                continue
            }
            val count = line.stops.count { onMap(line.system, it) }
            if (count == line.stops.size) available.add(line) else if (count > 0) partial.add(line)
        }
        // Group on whole routes including already-owned links, then project onto the sale list.
        whole.removeAll { line -> line.stops.any { !onMap(line.system, it) } }
        val parent = IntArray(whole.size) { it }
        fun root(i: Int): Int {
            var j = i
            while (parent[j] != j) j = parent[j]
            return j
        }
        val first = mutableMapOf<Pair<String, String>, Int>()
        for ((i, line) in whole.withIndex()) for (stop in line.stops) {
            val j = first.getOrPut(group(line) to stop) { i }
            val a = root(i)
            val b = root(j)
            parent[maxOf(a, b)] = minOf(a, b)
        }
        val groups = linkedMapOf<Int, MutableList<RealBranchLine>>()
        for ((i, line) in available.withIndex()) {
            val j = whole.indexOfFirst { it.id == line.id }
            groups.getOrPut(if (j < 0) -1 - i else root(j)) { mutableListOf() }.add(line)
        }
        return Sale(available, partial, bought, groups.values.toList())
    }

    data class Options(
        val realDepots: Boolean = true, val secondLeads: Boolean = true, val grades: Boolean = true,
        val corridors: Boolean = false, val align: Boolean = true, val islands: Boolean = true,
        val depot: Boolean = true, val whereItStood: Boolean = false, val joining: Boolean = false,
        val shared: Boolean = false, val clearing: Boolean = false, val besideThrough: Boolean = false,
        /** Decision 2305: laid onto the track the two lines share or refused (`onlyOnSharedTrack`), or in the lane beside it (`besideHost`). */
        val onlyOnSharedTrack: Boolean = false, val besideHost: Boolean = false,
        /** Decision 2549: whether a line's fast trains get the tracks of their own it is declared with (`laysExpressPairs`). */
        val expressPairs: Boolean = true,
    )

    data class Inputs(
        val hasTracedDepot: Boolean = false, val hasSecondLead: Boolean = false,
        val optionalDepot: Boolean = false, val hasHost: Boolean = false, val hasPlatformEnds: Boolean = false,
        /** Decision 2305: whether the line has a lane beside its host's track (`SharedCorridorSpec.besideHost`) and none of its own. */
        val hasLaneBesideHost: Boolean = false,
        /** Decision 2305: whether its lane lies on its host's drawing (`laysSharedTrack(of:)`): laid beside it before its islands are given up. */
        val laysSharedTrack: Boolean = false,
        val hasTrackLeft: Boolean = false, val sharesIslands: Boolean = false, val landCheckOnly: Boolean = false,
        val gradedSystems: Set<String> = setOf("jreast", "keikyu", "keisei", "metro", "mm", "toei", "tokyu"),
    )

    data class Attempt<T>(
        val value: T, val acquired: Boolean, val problem: Boolean = !acquired,
        val crossesTrack: Boolean = false, val followed: Set<Int> = emptySet(),
    )

    fun <T> offerFollowing(lay: (Set<Int>?) -> Attempt<T>): Attempt<T> {
        val level = lay(null)
        if (!level.problem || level.followed.isEmpty()) return level
        var best = lay(emptySet())
        val ordered = level.followed.sorted()
        if (ordered.size <= 1 || best.problem) return best
        for (left in listOf(ordered.first(), ordered.last())) {
            val tried = lay(level.followed - left)
            if (!tried.problem) return tried
        }
        var most = 0
        for (stops in listOf(ordered, ordered.asReversed())) {
            val kept = mutableSetOf<Int>()
            var last = best
            for (stop in stops) {
                val tried = lay(kept + stop)
                if (tried.problem) continue
                kept.add(stop)
                last = tried
            }
            if (kept.size > most) {
                most = kept.size
                best = last
            }
            if (kept.size >= ordered.size - 1) break
        }
        return best
    }

    fun <T> laidOffer(
        line: RealBranchLine, inputs: Inputs, options: Options = Options(), lay: (Options, Set<Int>?) -> Attempt<T>,
    ): Attempt<T> {
        fun probe(o: Options) = offerFollowing { lay(o, it) }
        fun offer(o: Options): Attempt<T> {
            if (line.leavesAt != null) {
                val joined = probe(o.copy(joining = true))
                if (!joined.problem) return joined
                if (joined.crossesTrack) for (shared in listOf(false, true)) {
                    val clear = probe(o.copy(joining = true, clearing = true, shared = shared))
                    if (!clear.problem) return clear
                }
            }
            val laid = probe(o)
            if (!laid.crossesTrack) return laid
            if (!o.whereItStood) {
                val through = probe(o.copy(besideThrough = true))
                if (!through.problem) return through
            }
            val raised = probe(o.copy(shared = true))
            if (!raised.problem) return raised
            for (shared in listOf(false, true)) {
                val clear = probe(o.copy(shared = shared, clearing = true))
                if (!clear.problem) return clear
            }
            return laid
        }
        // Outer retries restore all inner options before starting their own search.
        fun search(o: Options, depth: Int): Attempt<T> {
            if (depth == 6) return offer(o)
            val first = search(o, depth + 1)
            if (first.acquired || (inputs.landCheckOnly && depth != 5)) return first
            val plain = when (depth) {
                0 -> {
                    if (!o.realDepots || !inputs.hasTracedDepot) return first
                    if (inputs.hasSecondLead) {
                        val once = search(o.copy(secondLeads = false), 1)
                        if (once.acquired) return once
                    }
                    o.copy(realDepots = false)
                }
                1 -> if (o.grades && line.system in inputs.gradedSystems) o.copy(grades = false) else return first
                2 -> {
                    if (!o.corridors || !inputs.hasHost || o.onlyOnSharedTrack) return first
                    val apart = o.copy(corridors = false)
                    if (!inputs.hasLaneBesideHost) apart else {
                        val alone = search(apart, depth + 1)
                        if (alone.acquired) return alone
                        apart.copy(besideHost = true)
                    }
                }
                3 -> if (o.align && inputs.hasPlatformEnds && !inputs.hasTrackLeft) o.copy(align = false) else return first
                4 -> if (o.islands && inputs.sharesIslands && !o.onlyOnSharedTrack && !(o.corridors && inputs.hasHost && inputs.laysSharedTrack)) o.copy(islands = false) else return first
                else -> if (inputs.optionalDepot) o.copy(depot = false) else return first
            }
            return search(plain, depth + 1).takeIf { it.acquired } ?: first
        }
        return search(options, 0)
    }
}

package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ShinkansenThroughRunsEngine.Language

/** Decision 2212. Distances are in 1/64 metres, headways in minutes. */
internal object AutoServiceEngine {
    const val maximumCars = 4
    const val shortestLoopLeg = 2000L * 64
    private const val reach = 50L * 64
    data class Levels<T>(val peak: T, val offPeak: T, val low: T)
    sealed interface Window {
        data object AllDay : Window
        data class Hours(val open: Int, val close: Int) : Window
    }
    data class NewLine(val name: String, val stops: List<Int>, val targets: Levels<Long?>? = null,
                       val color: Int? = null, val window: Window? = null, val isFreight: Boolean? = null,
                       /** Decision 2574: true on a map whose trains keep right, null elsewhere. */
                       val keepsRight: Boolean? = null)
    data class Loop(val edge: Int, val start: Long, val end: Long, val geometry: PlayerCommandEngine.Record)
    data class AutoService(val newLine: NewLine?, val line: Int?, val loops: List<Loop>, val trains: Int,
                           val cars: Int, val language: Language, val service: Levels<Int>? = null) {
        /** This plan with its new line in [color] (decision 2452); this one where it makes no line or already has it. */
        fun opening(color: Int?): AutoService =
            if (newLine == null || newLine.color == color) this else copy(newLine = newLine.copy(color = color))
    }
    data class Leg(val from: Int, val to: Int, val edges: List<Int>, val distance: Long)
    data class PassingPlaceShortfall(val line: Int, val legs: List<Leg>, val others: List<Int>)
    data class LinePassingProfile(val passingStops: Int?, val sharedOtherTrains: Int) {
        fun hasShortfall(wanted: Int, readyFor: Int = 0) = passingStops != null &&
            maxOf(wanted + sharedOtherTrains, readyFor) - 1 > passingStops
    }
    data class Platform(val station: Int, val edge: Int, val start: Long, val end: Long)
    data class Station(val id: Int, val name: String, val closed: Boolean, val allowsService: Boolean)
    data class Train(val name: String, val cars: Int, val positioned: Boolean, val executing: Boolean = false,
                     val line: Int? = null, val pattern: Int? = null)
    data class Journey(val startEdge: Int?, val legs: List<Leg>, val roundTripMinutes: Long)
    data class Line(val id: Int, val name: String, val stops: List<Int>, val tracks: List<Int>? = null,
                    val journey: Journey? = null, val trains: List<Int> = emptyList(),
                    val patterns: List<List<Int>> = emptyList(), val ring: Boolean = false,
                    val assigned: List<Int> = trains + patterns.flatten())
    data class Snapshot(val lines: List<Line>, val stations: List<Station>, val platforms: List<Platform>,
                        val lengths: Map<Int, Long>, val exits: Map<Int, List<Int>>, val trains: Map<Int, Train>,
                        val carLength: Long) {
        fun line(id: Int) = lines.firstOrNull { it.id == id }
        fun station(id: Int) = stations.firstOrNull { it.id == id }
        fun platforms(id: Int) = platforms.filter { it.station == id }
        fun trainsOnTrack(line: Line) = line.assigned.count { trains[it]?.positioned == true }
        fun isPassingPlace(station: Station) = station.closed && platforms(station.id).size >= 2
        fun passengerStopCount(line: Line) = line.stops.distinct().count { station(it)?.allowsService == true }
        fun autoServiceCars(id: Int): Int {
            val line = line(id) ?: return 1
            if (carLength <= 0) return 1
            val shortest = line.stops.minOfOrNull { s -> platforms(s).maxOfOrNull { it.end - it.start } ?: 0 } ?: 0
            return (shortest / carLength).coerceIn(1, maximumCars.toLong()).toInt()
        }
        fun addedTrainCars(line: Line) = trains[line.trains.firstOrNull()]?.cars ?: autoServiceCars(line.id)
    }

    fun legEdges(journey: Journey): List<Leg> {
        var current = journey.startEdge ?: return emptyList()
        return journey.legs.map { leg ->
            val edges = (listOf(current) + leg.edges).distinct()
            current = leg.edges.lastOrNull() ?: current
            leg.copy(edges = edges)
        }
    }

    /** Immediate dominators of a synthetic sink. Exits combine the two ends of each edge. */
    fun edgesEveryWayRunsOver(starts: Set<Int>, goals: Set<Int>, exits: Map<Int, List<Int>>): Set<Int>? {
        val ids = mutableListOf<Int?>(null, null)
        val index = mutableMapOf<Int, Int>()
        val next = mutableListOf(mutableListOf<Int>(), mutableListOf())
        fun vertex(edge: Int) = index.getOrPut(edge) {
            ids.add(edge)
            next.add(mutableListOf())
            ids.lastIndex
        }
        next[0].addAll(starts.sorted().map(::vertex))
        var i = 2
        while (i < ids.size) {
            val edge = ids[i]!!
            if (edge in goals) next[i].add(1)
            next[i].addAll(exits[edge].orEmpty().map(::vertex))
            i++
        }
        val pred = List(ids.size) { mutableListOf<Int>() }
        next.forEachIndexed { from, list -> list.forEach { pred[it].add(from) } }
        if (pred[1].isEmpty()) return null
        val order = IntArray(ids.size) { -1 }
        val cursor = IntArray(ids.size)
        val post = mutableListOf<Int>()
        val stack = mutableListOf(0)
        order[0] = 0
        while (stack.isNotEmpty()) {
            val v = stack.last()
            if (cursor[v] == next[v].size) {
                order[v] = post.size
                post.add(stack.removeAt(stack.lastIndex))
            } else {
                val w = next[v][cursor[v]++]
                if (order[w] < 0) {
                    order[w] = 0
                    stack.add(w)
                }
            }
        }
        val dom = IntArray(ids.size) { -1 }
        dom[0] = 0
        var changed: Boolean
        do {
            changed = false
            for (v in post.asReversed()) {
                if (v == 0) continue
                var a = -1
                for (p in pred[v]) {
                    if (dom[p] < 0) continue
                    if (a < 0) a = p
                    var b = p
                    while (a != b) {
                        while (order[a] < order[b]) a = dom[a]
                        while (order[b] < order[a]) b = dom[b]
                    }
                }
                if (dom[v] != a) {
                    dom[v] = a
                    changed = true
                }
            }
        } while (changed)
        return generateSequence(dom[1]) { dom[it] }.takeWhile { it != 0 }.map { ids[it]!! }.toSet()
    }

    /** Cache lifetime is one immutable world revision. */
    class Analysis(val world: Snapshot) {
        private val cache = mutableMapOf<Int, Set<Int>>()
        fun singleTrackLength(edges: List<Int>, from: Int, to: Int): Long {
            fun ends(id: Int) = world.platforms(id).map { it.edge }.toSet()
            val every = edgesEveryWayRunsOver(ends(from), ends(to), world.exits)
            return edges.distinct().sumOf { if (every == null || it in every) world.lengths[it] ?: 0L else 0L }
        }
        private data class Facts(val profile: LinePassingProfile, val shortfall: PassingPlaceShortfall)
        private fun facts(id: Int): Facts? {
            val line = world.line(id) ?: return null
            val tracks = line.tracks ?: return null
            if (line.ring || 1 !in tracks) return null
            val single = legEdges(line.journey ?: return null).filter {
                it.to > it.from && tracks.getOrNull(it.from) == 1 && it.to < line.stops.size &&
                    singleTrackLength(it.edges, line.stops[it.from], line.stops[it.to]) * 2 > it.distance
            }
            if (single.isEmpty()) return null
            val edges = single.flatMap { it.edges }.toSet()
            val shared = mutableSetOf<Int>()
            val others = world.lines.filter { other ->
                if (other.id == id || other.assigned.isEmpty()) return@filter false
                val common = cache.getOrPut(other.id) {
                    other.journey?.let(::legEdges).orEmpty().flatMap { it.edges }.toSet()
                }.intersect(edges)
                shared.addAll(common)
                common.isNotEmpty()
            }
            val passing = line.stops.drop(1).dropLast(1).count { world.platforms(it).size >= 2 }
            val ordered = single.sortedWith(compareByDescending<Leg> { it.edges.any(shared::contains) }.thenByDescending { it.distance })
            return Facts(LinePassingProfile(passing, others.sumOf { it.assigned.size }),
                PassingPlaceShortfall(id, ordered, others.map { it.id }.sorted()))
        }
        fun linePassingProfile(id: Int) = facts(id)?.profile ?: LinePassingProfile(null, 0)
        fun passingPlaceShortfall(id: Int, wanted: Int, readyFor: Int = 0) =
            facts(id)?.takeIf { it.profile.hasShortfall(wanted, readyFor) }?.shortfall
        fun sharedSingleTrackShortfall(id: Int) = world.line(id)?.takeIf { it.assigned.isNotEmpty() }?.let { line ->
            passingPlaceShortfall(id, line.assigned.size)?.takeIf { it.others.isNotEmpty() }
        }
        fun singleTrackShortfall(id: Int): PassingPlaceShortfall? {
            val line = world.line(id) ?: return null
            sharedSingleTrackShortfall(id)?.let { return it }
            val n = world.trainsOnTrack(line)
            return if (n < 2) null else passingPlaceShortfall(id, n)?.takeIf { it.others.isEmpty() }
        }
        fun firstLineWithoutPlaceToPass(): Line? {
            val running = world.lines.filter { it.assigned.isNotEmpty() }
            return running.sortedBy { it.id }.firstOrNull {
                (running.size >= 2 || world.trainsOnTrack(it) >= 2) && singleTrackShortfall(it.id) != null
            }
        }
    }

    open class Failure(reason: String) : RuntimeException(reason)
    class TrackReserved(val train: Int) : Failure("trackReserved($train)")
    data class Staffing(val type: String?)
    data class Purchase(val type: String?, val cars: Int, val price: Long)
    data class Offer(val line: Int, val index: Int)

    /** A fork must isolate all mutations. GameCore rejections are surfaced as Failure. */
    interface World {
        val snapshot: Snapshot
        val balance: Long
        fun fork(): World
        fun pricingCopy(): World
        fun commit(trial: World)
        fun createLine(name: String, stops: List<Int>): Int
        fun setTargets(id: Int, targets: Levels<Long?>)
        fun setColor(id: Int, color: Int)
        fun setWindow(id: Int, window: Window)
        fun setFreight(id: Int)
        /** Whether trains on this map keep right (`GameWorld.runsOnTheRight`, decision 2574). */
        val runsOnTheRight: Boolean get() = false
        fun setKeepsRight(id: Int)
        fun offers(station: Int): List<Offer>
        fun setStops(id: Int, stops: List<Int>)
        fun planLoop(edge: Int, distance: Long, left: Boolean): Loop?
        fun build(loop: Loop): Int
        fun unassign(train: Int)
        fun stopService(train: Int)
        fun unplace(train: Int)
        fun assign(train: Int, line: Int, pattern: Int?)
        fun serviceCounts(line: Int, pattern: Int?): List<Int>
        fun place(train: Int, line: Int, where: Placement): Boolean
        fun staffing(id: Int, headway: Long): Staffing?
        fun purchaseCost(type: String?, cars: Int): Long
        fun addTrains(count: Int, type: String?, cars: Int, id: Int, language: Language, farEnd: Boolean): Pair<Int, Int>
    }
    enum class Placement { START, FAR_END, ANY_STOP }

    private inline fun <T> attempt(block: () -> T): T? = try { block() } catch (_: Failure) { null }
    private fun insert(stops: List<Int>, index: Int, station: Int) =
        stops.toMutableList().apply { add(index.coerceIn(0, size), station) }

    fun runsEveryTrainOnItsTrack(id: Int, pattern: Int?, train: Int, world: World): Boolean {
        val before = world.fork()
        attempt { before.assign(train, id, pattern) } ?: return false
        val line = before.snapshot.line(id) ?: return false
        val trains = if (pattern == null) line.trains else line.patterns[pattern]
        return trains.count { it != train && before.snapshot.trains[it]?.positioned == true } >=
            (before.serviceCounts(id, pattern).maxOrNull() ?: 0)
    }

    fun apply(plan: AutoService, world: World): PlayerCommandEngine.Outcome {
        val outcome = PlayerCommandEngine.Outcome()
        val id = plan.newLine?.let { new ->
            val line = world.createLine(new.name, new.stops)
            new.targets?.let { world.setTargets(line, it) }
            new.color?.let { world.setColor(line, it) }
            new.window?.let { world.setWindow(line, it) }
            if (new.isFreight == true) world.setFreight(line)
            if (new.keepsRight == true) world.setKeepsRight(line)
            line
        } ?: plan.line?.takeIf { world.snapshot.line(it) != null } ?: throw Failure("unknownLine(${plan.line ?: 0})")
        val lifted = mutableListOf<Triple<Int, Int, Int?>>()
        for (loop in plan.loops) {
            var station: Int
            while (true) {
                val trial = world.fork()
                try {
                    val built = trial.build(loop)
                    world.commit(trial)
                    station = built
                    break
                } catch (e: TrackReserved) {
                    val train = world.snapshot.trains[e.train] ?: throw e
                    if (lifted.size >= world.snapshot.trains.size || train.line == null) throw e
                    world.unassign(e.train)
                    if (train.executing) world.stopService(e.train)
                    if (world.snapshot.trains[e.train]?.positioned == true) world.unplace(e.train)
                    lifted += Triple(e.train, train.line, train.pattern)
                }
            }
            for (stop in world.offers(station)) {
                val line = world.snapshot.line(stop.line) ?: continue
                if (stop.index <= line.stops.size) world.setStops(line.id, insert(line.stops, stop.index, station))
            }
            outcome.number++
        }
        for ((train, line, pattern) in lifted) {
            if (world.snapshot.line(line)?.journey == null) throw TrackReserved(train)
            if (plan.newLine == null && plan.trains == 0 && runsEveryTrainOnItsTrack(line, pattern, train, world)) {
                outcome.parked += world.snapshot.trains[train]?.name.orEmpty()
                continue
            }
            val placed = Placement.entries.firstNotNullOfOrNull { where ->
                val trial = world.fork()
                trial.takeIf { attempt { trial.place(train, line, where) } == true }
            } ?: throw TrackReserved(train)
            world.commit(placed)
            world.assign(train, line, pattern)
            outcome.left += world.snapshot.trains[train]?.name.orEmpty()
        }
        if (plan.trains > 0 && world.snapshot.line(id)?.journey != null) {
            val (held, unfit) = world.addTrains(plan.trains, world.staffing(id, 2)?.type, plan.cars, id, plan.language, true)
            outcome.held = held
            outcome.unfit = unfit
            val line = world.snapshot.line(id)
            val count = line?.trains?.size ?: 0
            if (line?.journey != null && count > 0) {
                fun headway(n: Int?): Long {
                    val divisor = (n ?: count).coerceIn(1, count)
                    return maxOf(2L, (line.journey.roundTripMinutes + divisor - 1) / divisor)
                }
                val s = plan.service
                world.setTargets(id, Levels(headway(s?.peak), headway(s?.offPeak), headway(s?.low)))
            }
        }
        outcome.line = world.snapshot.line(id)
        return outcome
    }

    private data class Gap(val edge: Int, val start: Long, val end: Long, val between: Boolean)
    fun passingLoopPlan(world: World, edges: List<Int>, from: Int?, to: Int?): Loop? {
        val s = world.snapshot
        val ordered = edges.mapNotNull { id -> s.lengths[id]?.let { id to it } }.sortedByDescending { it.second }
        fun at(edge: Int, distance: Long): Loop? {
            for (left in listOf(true, false)) {
                val plan = world.planLoop(edge, distance, left) ?: continue
                if (s.platforms.none { it.edge == plan.edge && it.start < plan.end + reach && plan.start - reach < it.end })
                    return plan
            }
            return null
        }
        for ((edge, length) in ordered) at(edge, length / 2)?.let { return it }
        if (from == null || to == null) return null
        val gaps = mutableListOf<Gap>()
        for ((edge, length) in ordered) {
            var start = 0L
            var low: Int? = null
            fun inLeg(id: Int?) = id == null || id == from || id == to
            fun gap(end: Long, high: Int?) {
                if (inLeg(low) && inLeg(high) && end > start)
                    gaps += Gap(edge, start, end, low != null && high != null)
            }
            for (p in s.platforms.filter { it.edge == edge }.sortedBy { it.start }) {
                gap(p.start, p.station)
                start = p.end
                low = p.station
            }
            gap(length, null)
        }
        return gaps.sortedWith(compareByDescending<Gap> { it.between }.thenByDescending { it.end - it.start })
            .firstNotNullOfOrNull { at(it.edge, (it.start + it.end) / 2) }
    }

    data class LineOpeningPreview(val cost: Long, val train: Boolean, val loop: Boolean) {
        fun contentsText(language: Language) = when {
            train && loop -> language.text("With a train and a passing loop", "含一列車與一處待避線", "列車1本と待避線1か所付き")
            train -> language.text("With a train", "含一列車", "列車1本付き")
            loop -> language.text("With a passing loop", "含一處待避線", "待避線1か所付き")
            else -> language.text("No train yet", "還沒有列車", "列車なし")
        }
        fun text(language: Language, money: (Long) -> String) = contentsText(language) + " · " + money(cost)
    }
    data class Feasible(val plan: AutoService, val trainInTheWay: Boolean)
    fun feasible(plan: AutoService, base: World): Feasible? {
        try {
            apply(plan, base.fork())
            return Feasible(plan, false)
        } catch (e: Failure) {
            if (plan.loops.isEmpty()) return null
            val without = plan.copy(loops = emptyList())
            attempt { apply(without, base.fork()) } ?: return null
            return Feasible(without, e is TrackReserved)
        }
    }

    fun runsLinesForThePlayer(byHand: Boolean, management: Boolean, simple: Boolean) = !byHand && management && simple

    class Session(val world: World, val language: Language) {
        private var opening: Pair<Pair<List<Int>, Long>, LineOpeningPreview?>? = null
        private var passing: Pair<Pair<Int, Long>, PassingPlaceShortfall?>? = null

        fun passingLoopsNeeded(id: Int, wanted: Int, readyFor: Int = 0, shortestLeg: Long = 0,
                               limit: Int = 1, base: World = world): List<Loop> {
            val scratch = base.fork()
            val plans = mutableListOf<Loop>()
            while (plans.size < limit) {
                val facts = Analysis(scratch.snapshot).passingPlaceShortfall(id, wanted, readyFor) ?: break
                val planner = if (plans.isEmpty()) world else scratch
                val stops = scratch.snapshot.line(id)?.stops.orEmpty()
                val loop = facts.legs.asSequence().filter { it.distance >= shortestLeg }.firstNotNullOfOrNull {
                    passingLoopPlan(planner, it.edges, stops.getOrNull(it.from), stops.getOrNull(it.to))
                } ?: break
                plans += loop
                if (plans.size == limit) break
                attempt { apply(AutoService(null, id, listOf(loop), 0, 1, language), scratch) } ?: break
            }
            return plans
        }

        fun autoServicePlan(name: String, stops: List<Int>, targets: Levels<Long?>?, trains: Int = 1): AutoService? {
            val scratch = world.fork()
            val keepsRight = if (world.runsOnTheRight) true else null
            val id = attempt { scratch.createLine(name, stops) } ?: return null
            if (keepsRight == true) attempt { scratch.setKeepsRight(id) }
            if (scratch.snapshot.line(id)?.journey == null) return null
            var edited = stops
            for (station in scratch.snapshot.stations) {
                if (!scratch.snapshot.isPassingPlace(station) || station.id in edited) continue
                val offer = scratch.offers(station.id).firstOrNull { it.line == id } ?: continue
                val longer = insert(edited, offer.index, station.id)
                if (attempt { scratch.setStops(id, longer) } != null) edited = longer
            }
            val loops = passingLoopsNeeded(id, trains, trains + 1, if (trains > 1) 0 else shortestLoopLeg, trains, scratch)
            return AutoService(NewLine(name, edited, targets, keepsRight = keepsRight), null, loops, trains, scratch.snapshot.autoServiceCars(id), language)
        }

        fun autoServicePlan(id: Int): AutoService? {
            val line = world.snapshot.line(id) ?: return null
            if (line.ring || line.journey == null) return null
            val n = line.assigned.size
            return AutoService(null, id, passingLoopsNeeded(id, n + 1, limit = maxOf(1, n)), 1,
                world.snapshot.addedTrainCars(line), language)
        }

        fun addedTrainPurchase(id: Int): Purchase? {
            val line = world.snapshot.line(id)?.takeUnless { it.ring } ?: return null
            val plan = world.staffing(id, 2) ?: return null
            val cars = world.snapshot.addedTrainCars(line)
            return Purchase(plan.type, cars, world.purchaseCost(plan.type, cars))
        }

        fun lineOpeningPreview(enabled: Boolean, stops: List<Int>, revision: Long, name: String,
                               now: Boolean = false, waits: (() -> Unit) -> Boolean = { false }): LineOpeningPreview? {
            if (!enabled || stops.size < 2) return null
            val key = stops.toList() to revision
            opening?.let { if (it.first == key) return it.second }
            if (!now && waits { lineOpeningPreview(enabled, key.first, revision, name, true) }) return null
            val preview = autoServicePlan(name, stops, null)?.let { feasible(it, world) }?.let {
                val trial = world.pricingCopy()
                val balance = trial.balance
                val result = attempt { apply(it.plan, trial) } ?: return@let null
                LineOpeningPreview(balance - trial.balance, !result.line?.trains.isNullOrEmpty(), result.number > 0)
            }
            opening = key to preview
            return preview
        }

        fun selectedLinePassingShortfall(id: Int?, revision: Long): PassingPlaceShortfall? {
            val key = (id ?: return null) to revision
            passing?.let { if (it.first == key) return it.second }
            return Analysis(world.snapshot).singleTrackShortfall(id).also { passing = key to it }
        }

        fun addTrainToSelectedLine(id: Int, actions: Actions) = perform(id, true, actions)
        fun addPassingLoopToSelectedLine(id: Int, actions: Actions) = perform(id, false, actions)
        private fun perform(id: Int, addTrain: Boolean, actions: Actions) {
            val line = world.snapshot.line(id) ?: return
            val name = line.name
            val plan = if (addTrain) autoServicePlan(id) ?: return actions.failure(language.text("${name}'s trains cannot run yet: build track joining its stations, with a platform at each.", "${name} 的列車還不能行駛：請先鋪設連接各站的軌道，並在每站設置月台。", "${name}の列車はまだ走れません：各駅を結ぶ線路を敷き、各駅にホームを設けてください。"))
            else {
                val n = if (Analysis(world.snapshot).sharedSingleTrackShortfall(id) == null)
                    world.snapshot.trainsOnTrack(line) else line.assigned.size
                val loops = passingLoopsNeeded(id, n, limit = maxOf(1, n - 1))
                if (loops.isEmpty()) return actions.failure(language.text("There is no room for a passing loop on ${name}'s single track: build a second track beside it instead.", "${name} 的單線上沒有地方放待避線，請改在旁邊加一條軌道。", "${name}の単線には待避線を置く余地がありません：代わりに横にもう1本線路を敷いてください。"))
                AutoService(null, id, loops, 0, 1, language)
            }
            try {
                apply(plan, world.fork())
            } catch (e: Failure) {
                if (e is TrackReserved && plan.loops.isNotEmpty()) {
                    return actions.failure(if (addTrain) language.text("${name} needs a passing loop for another train, and a train is on that track now. Tap again once it has passed.", "${name} 要再加一列車得先加待避線，但那段單線上現在有列車。等它開過去再按一次。", "${name}に列車を追加するには待避線が必要ですが、今その線路に列車がいます。通過後にもう一度タップしてください。") else language.text("A train is on that track now. Tap again once it has passed.", "那段軌道上現在有列車，等它開過去再按一次。", "今その線路に列車がいます。通過後にもう一度タップしてください。"))
                }
            }
            val balance = world.balance
            val built = actions.perform(plan) { outcome ->
                val cost = actions.money(balance - world.balance)
                if (addTrain) autoServiceText(plan, outcome, id, cost, world.snapshot, language, blocked = actions.blocked(id))
                else language.text("Added a passing loop for ${cost}: ${name}'s trains and the others on that track pass each other there.", "加了一處待避線，花費 ${cost}：${name} 和同一段單線上的列車會在那裡交會。", "${cost}で待避線を追加しました：${name}の列車と同じ線路の他の列車がそこで行き違います。") + liftedText(outcome, language)
            }
            if (built != null) actions.trackSound()
            if (addTrain) actions.pointToBlocker(id, built)
        }
    }

    interface Actions {
        fun failure(text: String)
        fun money(amount: Long): String
        fun blocked(id: Int): String?
        fun perform(plan: AutoService, message: (PlayerCommandEngine.Outcome) -> String): PlayerCommandEngine.Outcome?
        fun trackSound()
        fun pointToBlocker(id: Int, built: PlayerCommandEngine.Outcome?)
    }

    fun passingWarningText(id: Int, world: Snapshot, language: Language): String {
        val shortfall = Analysis(world).singleTrackShortfall(id) ?: return ""
        if (shortfall.others.isNotEmpty()) return ""
        return passingShortfallText(shortfall, world, language, true)
    }

    fun passingShortfallText(shortfall: PassingPlaceShortfall, world: Snapshot, language: Language, warning: Boolean = false): String {
        val line = world.line(shortfall.line) ?: return ""
        val name = line.name
        val leg = shortfall.legs.firstOrNull() ?: return ""
        val from = world.station(line.stops.getOrNull(leg.from) ?: return "")?.name.orEmpty()
        val to = world.station(line.stops.getOrNull(leg.to) ?: return "")?.name.orEmpty()
        val count = world.trainsOnTrack(line)
        if (warning) return language.text(" Its single track has no place for ${count} trains to pass between ${from} and ${to}, so they would stand waiting for each other: tap Add a Passing Loop Here on the line's card.", "單線上 ${from}—${to} 沒有地方讓 ${count} 列車交會，會互相等著不動：請在路線卡按「在這裡加待避線」。", "単線の${from}〜${to}間に${count}本の列車が行き違う場所がなく、互いに待ち続けます：路線カードの「ここに待避線を追加」をタップしてください。")
        if (shortfall.others.isEmpty()) return language.text("${name}'s ${count} trains have no place to pass on the single track between ${from} and ${to}: they stand waiting for each other. A passing loop there lets them pass.", "${name} 的 ${count} 列車在 ${from}—${to} 的單線上沒有地方交會，會互相等著不動。在那裡加一處待避線就能交會。", "${name}の列車${count}本は、${from}〜${to}間の単線で行き違う場所がなく、互いに待ち続けています。そこに待避線を造ると行き違えます。")
        val others = shortfall.others.mapNotNull { world.line(it)?.name }.joinToString(language.text(", ", "、", "、"))
        return language.text("${name} shares the single track between ${from} and ${to} with ${others}, with no place to pass: a train may turn back early at ${from}. A passing loop lets them pass.", "${name} 和 ${others} 共用 ${from}—${to} 的單線，中間沒有地方交會，列車可能會在${from}提早折返。加一處待避線就能交會。", "${name}は${from}〜${to}間の単線を${others}と共用し、行き違う場所がありません：列車が${from}で早めに折り返すことがあります。待避線を造ると行き違えます。")
    }

    fun autoServiceText(plan: AutoService, outcome: PlayerCommandEngine.Outcome, id: Int, cost: String,
                        world: Snapshot, language: Language, loopWaits: Boolean = false, blocked: String? = null): String {
        val line = world.line(id) ?: return ""
        val name = line.name
        val count = line.trains.size
        val stops = world.passengerStopCount(line)
        val text = when {
            plan.newLine == null -> language.text("${name} now runs ${count} ${if (count == 1) "train" else "trains"}, for ${cost}.", "${name} 現在有 ${count} 列車，花費 ${cost}。", "${name}は列車${count}本の運行になりました（${cost}）。")
            count == 0 -> language.text("Created ${name} with ${stops} stops.", "已建立 ${name}，共 ${stops} 站。", "${name}を作成しました（${stops}駅）。")
            count == 1 -> language.text("Created ${name} with ${stops} stops and a train, for ${cost}.", "已建立 ${name}，共 ${stops} 站，配了一列車，花費 ${cost}。", "${name}を作成しました（${stops}駅、列車1本、${cost}）。")
            else -> language.text("Created ${name} with ${stops} stops and ${count} trains, for ${cost}.", "已建立 ${name}，共 ${stops} 站，配了 ${count} 列車，花費 ${cost}。", "${name}を作成しました（${stops}駅、列車${count}本、${cost}）。")
        }
        val loops = when {
            outcome.number > 1 -> language.text(" ${outcome.number} passing loops went in on its single track, so its trains pass each other there.", "單線上加了 ${outcome.number} 處待避線，列車會在那裡交會。", "単線に待避線を${outcome.number}か所追加し、列車がそこで行き違います。")
            outcome.number > 0 -> language.text(" A passing loop went in on its single track, so its trains pass each other there.", "單線上加了待避線，列車會在那裡交會。", "単線に待避線を追加し、列車がそこで行き違います。")
            loopWaits -> language.text(" Its passing loop is not in yet: a train is on that track now. Once it has passed, tap Add a Train and the loop goes in with the next train.", "待避線還沒蓋：那段單線上現在有列車。等它開過去再按「加開一列車」，待避線會和下一列車一起蓋。", "待避線はまだ造られていません：今その線路に列車がいます。通過後に「列車を追加」をタップすると、次の列車と一緒に造られます。")
            else -> ""
        }
        val held = when {
            outcome.held > 0 && blocked != null -> language.text(" The new train waits off the track: ", "新的列車還沒放上軌道：", "新しい列車は線路外で待機中：") + blocked
            outcome.held + outcome.unfit > 0 -> language.text(" The new train waits off the track: there is no room at the line's ends. Try again when a train has left.", "新的列車還沒放上軌道：路線兩端都沒有空位。等列車開出後再試一次。", "新しい列車は線路外で待機中：路線の両端に空きがありません。列車が出た後に再試行してください。")
            else -> ""
        }
        return text + loops + liftedText(outcome, language) + held
    }

    fun liftedText(outcome: PlayerCommandEngine.Outcome, language: Language): String {
        val count = outcome.left.size
        val text = if (count == 0) "" else language.text(" ${count} ${if (count == 1) "train was" else "trains were"} in the way and went back to the start of ${if (count == 1) "its" else "their"} line.", "有 ${count} 列車擋在那段軌道上，已經回到路線起點。", "支障となった列車${count}本は路線の始発に戻りました。")
        if (outcome.parked.isEmpty()) return text
        val names = outcome.parked.joinToString(language.text(", ", "、", "、"))
        return text + language.text(" ${names} left the track: the line already runs every train it can there. Give ${if (outcome.parked.size == 1) "it" else "them"} another line, or sell ${if (outcome.parked.size == 1) "it" else "them"}.", "${names} 先離開軌道：這條線在那裡能跑的列車已經都在跑了。可以配到別條線，或賣掉。", "${names}は線路から外れました：この路線はそこで走れる列車をすべて運行中です。別の路線に配属するか、売却してください。")
    }
}

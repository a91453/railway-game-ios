package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AutoServiceEngine as A
import io.github.a91453.railwaygame.PlayerCommandEngine as C
import io.github.a91453.railwaygame.ShinkansenThroughRunsEngine as S
import io.github.a91453.railwaygame.ShinkansenThroughRunsEngine.KansaiShinkansenThroughRuns as K
import java.io.File
import java.security.MessageDigest
import org.junit.Assert.*
import org.junit.Test

class AutoThroughCommandEnginesTest {
    private fun sha(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') }

    @Test fun swiftSourceLocks() {
        val root = generateSequence(File("").absoluteFile) { it.parentFile }.first { it.resolve("Sources/GamePresentation").isDirectory }
        fun check(name: String, hash: String) =
            assertEquals(name, hash, sha(root.resolve("Sources/GamePresentation/$name.swift").readBytes()))
        check("AutoService", "ff84339586c013a49390f756f3b494f0e5d9016dd6c739006eee514b93f53c66")
        check("ShinkansenThroughRuns", "2ed3b497e0c21e87c387a17cbb5d77efbcf971485968d2681884ff892ca50ccd")
        check("PlayerCommand", "633e90840af7daa0e959f1e89c08e473235a2812e03efc345eed06610b6bb164")
    }

    private fun track(i: Int) = """{"kind":"buildTrack","start":{"kind":"node","node":$i},"end":{"kind":"point","point":[1,2]},"from":[1,2,3],"to":[4,5,6],"transitions":[0,0],"structure":"surface","ground":[],"mountain":${i%2 == 0}}"""

    /** Swift 6.4.4, unmodified debug modules, UTF-8, LF after every row, JSONEncoder.sortedKeys. */
    @Test fun swiftSweep() {
        val rows = buildString {
            fun runs(list: List<S.Run>) {
                for (r in list) {
                    val times = r.times.joinToString(",") { "${it.arrival}/${it.departure}" }
                    appendLine("${r.from}>${r.to}:${r.days}:${r.passes}:$times")
                }
            }
            runs(S.makeRuns())
            runs(K.makeRuns())
            for (k in listOf(1, 6)) {
                val h = 7 - k
                val originals = S.kagoshimaRuns.mapIndexed { i, slot ->
                    val a = slot.minute * 60 + 29 - if (slot.north) 3600 else 0
                    S.Run(if (slot.north) k else h, if (slot.north) h else k, listOf(S.Time(a), S.Time(a + 3600)),
                        i + 1, listOf(2, 3, 4, 5))
                }
                val taken = S.takenRuns(S.Line(1, emptyList(), originals), k, h)
                appendLine(taken.taken)
                runs(taken.runs)
            }
            for (p in listOf(null, 0, 1, 2, 5)) for (s in 0..4) {
                val profile = A.LinePassingProfile(p, s)
                for (n in 0..8) for (r in 0..9) appendLine(if (profile.hasShortfall(n, r)) 1 else 0)
            }
            for (lang in S.Language.entries) {
                appendLine(S.lineName(lang))
                appendLine(K.lineName(lang))
                for (a in listOf(false, true)) for (b in listOf(false, true))
                    appendLine(A.LineOpeningPreview(0, a, b).contentsText(lang))
            }
            for (i in 1..64) {
                for (c in listOf(C.decode(track(i)), C.decode("""{"kind":"removeTrack","edge":$i}"""))) {
                    appendLine("${c.name} ${C.actionText(c, S.Language.english) ?: "-"} ${c.encode()}")
                }
            }
        }
        assertEquals("d344a0087be6be25865aaefb6cdcdea57be553a944aa98854c1043cf47ac4eed", sha(rows.toByteArray()))
    }

    @Test fun dominatorsMatchRemovalOnEveryDirectedFourVertexGraphWithoutSelfLoops() {
        val nodes = (0..3).toList()
        val arcs = nodes.flatMap { a -> nodes.filter { it != a }.map { a to it } }
        for (mask in 0 until (1 shl arcs.size)) {
            val exits = arcs.filterIndexed { i, _ -> mask and (1 shl i) != 0 }.groupBy({ it.first }, { it.second })
            for ((starts, goals) in listOf(setOf(0) to setOf(3), setOf(0, 1) to setOf(2, 3))) {
                fun reached(skip: Int): Boolean {
                    val seen = (starts - skip).toMutableSet()
                    repeat(4) { seen.addAll(seen.flatMap { exits[it].orEmpty() }.filterNot { it == skip }) }
                    return seen.any { it in goals }
                }
                val expected = if (reached(-1)) nodes.filterNot(::reached).toSet() else null
                assertEquals("mask=$mask", expected, A.edgesEveryWayRunsOver(starts, goals, exits))
            }
        }
    }

    @Test fun sharedLegFirstAndStrictHalfDistance() {
        val journey = A.Journey(1, listOf(A.Leg(0, 1, listOf(2, 1, 2), 200), A.Leg(1, 2, listOf(3), 150)), 30)
        val line = A.Line(4, "X", listOf(1, 2, 3), listOf(1, 1), journey, listOf(1))
        val other = A.Line(2, "Y", listOf(4, 3), journey = A.Journey(3, listOf(A.Leg(0, 1, listOf(3), 1)), 2),
            patterns = listOf(listOf(2)))
        val world = A.Snapshot(listOf(line, other), emptyList(), emptyList(), mapOf(1 to 100L, 2 to 1L, 3 to 90L),
            emptyMap(), emptyMap(), 10)
        assertEquals(listOf(1, 0), A.Analysis(world).singleTrackShortfall(4)!!.legs.map { it.from })
        assertEquals(4, A.Analysis(world).firstLineWithoutPlaceToPass()?.id)
        val half = world.copy(lengths = world.lengths + (1 to 99L))
        assertEquals(listOf(1), A.Analysis(half).singleTrackShortfall(4)!!.legs.map { it.from })
        assertNull(A.Analysis(world.copy(lines = listOf(line))).singleTrackShortfall(4))
        assertNull(A.Analysis(world.copy(lines = listOf(line.copy(ring = true), other))).singleTrackShortfall(4))
    }

    @Test fun nestedStepsValidationAndCanonicalEncoding() {
        val t = track(1)
        val double = C.decode("""{"kind":"buildDoubleTrackChain","parallelChain":[$t],"crossovers":[]}""")
        assertEquals("make this track double", C.actionText(double, S.Language.english))
        assertEquals(emptyList<Any>(), double.record.array("stretches"))
        assertNull(double.record.array("crossovers"))
        val edit = C.decode("""{"kind":"edit","edit":{"purchaseTrain":{"name":"A"}}}""")
        assertEquals("purchaseTrain", edit.name)
        assertEquals("買列車", C.actionText(edit, S.Language.traditionalChinese))
        // Decision 2303: a train on the track given other cars.
        val refit = C.decode("""{"kind":"edit","edit":{"refitTrainCars":{"_0":3,"cars":6}}}""")
        assertEquals("refitTrainCars", refit.name)
        assertEquals("加掛車廂", C.actionText(refit, S.Language.traditionalChinese))
        assertEquals("車両を増結", C.actionText(refit, S.Language.japanese))
        val plan = A.AutoService(A.NewLine("A", listOf(1, 3), A.Levels(4, null, null)), null, emptyList(), 2, 3,
            S.Language.japanese, A.Levels(2, 1, 0))
        val auto = C.autoService(plan)
        assertEquals(plan, C.decodeAutoService(C.decode(auto.encode()).record.obj("autoService")!!))
        val remove = """{"kind":"removeTrack","edge":1}"""
        val platform = """{"kind":"addPlatform","edge":2,"startDistance":0,"endDistance":5,"station":1}"""
        val point = """{"x":0,"y":0,"z":0}"""
        val turnout = """{"position":$point,"leaving":[1,0]}"""
        val curve = """{"straight":{}}"""
        val add = """{"kind":"addPlatformTrack","platformTrack":{"platform":{"edge":1,"station":2,"start":0,"end":5},"near":$turnout,"far":$turnout,"beside":[$point,$point],"curves":[$curve,$curve,$curve],"structure":"surface"}}"""
        val layout = """{"kind":"buildStationLayout","layout":"singleSide","steps":[$platform,$add,$remove]}"""
        assertEquals(C.decode(layout), C.decode(C.decode(layout).encode()))
        for (bad in listOf(layout.replace("$add,$remove", "$remove,$add"), t.replace("surface", "other"),
            t.replace("[1,2,3]", "[1,2]"), t.replace("[0,0]", "[0]"), t.replace("[]", "[3]"),
            """{"kind":"buildTrackChain","stretches":[$remove]}""", """{"kind":"acquireRealLines","acquisitions":[]}""",
            """{"kind":"rebuildStationAsIsland","station":1,"steps":[$add,$remove]}""",
            """{"kind":"buildStationCrossovers","station":1,"crossovers":[]}""")) {
            assertThrows(IllegalArgumentException::class.java) { C.decode(bad) }
        }
    }

    private class Railway : S.World {
        override var lines = emptyMap<String, S.Line>()
        override var acquisitions = emptyMap<String, Int>()
        override var edges = emptyList<S.Edge>()
        override var trains = emptyList<S.Train>()
        var names = emptyList<String>()
        var berths = emptyList<S.Platform>()
        var joined = emptyList<S.Platform>()
        override fun name(id: Int) = names.getOrNull(id)
        override fun position(id: Int) = S.Vector(id.toDouble(), 0.0)
        override fun direction(edge: Int, distance: Long) = S.Vector(1.0, 0.0)
        override fun middle(p: S.Platform) = S.Vector(0.0, p.edge.toDouble())
        override fun platforms(station: Int) = berths.filter { it.station == station }
        override fun platformLength(cars: Int) = cars * 20L
        override fun hakataDepots(line: Int) = setOf(10)
        override fun joinedEnd(station: Int, line: Int) = joined
        override fun path(start: S.Step, offset: Long, station: Int, length: Long) = emptyList<S.Step>()
    }

    @Test fun directedWalkTrimsAndRejectsReversals() {
        val w = Railway()
        w.edges = listOf(S.Edge(1, 0, 1, 100), S.Edge(2, 1, 2, 100), S.Edge(3, 1, 3, 100),
            S.Edge(4, 3, 4, 100), S.Edge(5, 5, 1, 100))
        val base = listOf(S.Step(1, true), S.Step(2, true))
        val target = S.Platform(1, 4, 0, 90)
        assertEquals(listOf(1, 3, 4), S.walk(target, base, w)?.map { it.edge })
        assertNull(S.walk(target.copy(edge = 5), base, w))
        assertNull(S.walk(target, base.take(1), w))
        assertEquals(base, S.walk(target.copy(edge = 2), base, w))
    }

    @Test fun kansaiRestoresOnlyMissingDeparturesAndUsesFreeBerths() {
        val w = Railway()
        w.names = listOf("新神戶", "新大阪", "京都")
        val east = S.Run(0, 1, listOf(S.Time(100), S.Time(794)), days = 3, lane = "outer")
        val line = S.Line(10, listOf(0, 1), listOf(east, K.makeRuns().first().copy(to = 1)), (1..8).toSet())
        w.lines = mapOf(K.sanyoRealLine to line)
        w.acquisitions = mapOf(K.realLineID to 11)
        w.berths = (1..4).map { S.Platform(0, it, 0, 320) } + (5..8).map { S.Platform(1, it, 0, 320) }
        w.joined = w.berths.takeLast(2)
        w.trains = listOf(S.Train(4, listOf(3), listOf(2), listOf(1)))
        val spare = (1..3).map { S.PieceAt(it, 0.5) }
        assertNull(K.plan(K.sanyoRealLine, spare.take(2), S.Language.english, w))
        val plan = K.plan(K.sanyoRealLine, spare, S.Language.english, w)!!
        assertEquals(listOf(3, 1, 2), plan.trains.map { it.at.piece })
        assertEquals(listOf(1), plan.takesRuns)
        val returned = K.runsGivenBack(11, w)!!.second
        assertEquals(17, returned.size)
        assertEquals(K.eastTakenDepartures.drop(1), returned.map { it.times.first().departure })
        assertTrue(returned.all { it.lane == "outer" && it.days == 3 && it.times.last().arrival - it.times.first().departure == 694L })
        val routes = K.routePreferences(listOf(0, 1, 2), K.sanyoRealLine, w.berths.take(4), w)
        assertEquals(listOf(7, 5, 4, 4), routes.map { it.platform.edge })
        assertEquals(listOf(2), routes[2].alternates.map { it.edge })
    }

    @Test fun kyushuUsesDepotThenTerminalAndFallsBackWhenSlotsRunOut() {
        val w = Railway()
        w.names = listOf("鹿兒島中央", "熊本", "久留米", "新鳥栖", "博多", "小倉")
        val run = S.Run(0, 4, listOf(S.Time(100), S.Time(432 * 60L)))
        val key = "kyushu"
        w.lines = mapOf(key to S.Line(1, (0..4).toList(), listOf(run, run), (1..12).toSet(), listOf(10, 9, 8)))
        w.berths = listOf(8, 9, 10, 0, 0, 0, 1, 1, 1).mapIndexed { i, id -> S.Platform(id, i + 1, 0, 200) }
        w.joined = (10..13).map { S.Platform(4, it, 0, 200) }
        val spare = (1..3).map { S.PieceAt(it, 0.5) }
        val plan = S.plan(key, spare, 1, S.Language.english, w)!!
        assertEquals(listOf(8, 9, 10), plan.depots)
        assertEquals(listOf(1, 2, 4, 5, 6), plan.trains.mapNotNull { it.onPlatform?.edge })
        assertEquals(listOf(0), plan.takesRuns)
        assertEquals(listOf(12, 11, 4), S.routePreferences((0..5).toList(), key, emptyList(), w, runs =
            plan.runs + S.Run(5, 0, emptyList())).map { it.platform.edge })
        w.trains = listOf(S.Train(20, listOf(7), listOf(8), listOf(9)))
        val fallback = S.plan(key, spare, 2, S.Language.english, w)!!
        assertEquals(50, fallback.runs.size)
        assertEquals(listOf(7, 8, 9), fallback.trains.mapNotNull { it.onPlatform?.edge })
        assertNull(S.plan(key, spare, 3, S.Language.english, w))
    }

    /** Value-copy fake with a train occupying the loop. A failed build mutates its trial balance. */
    /** Decision 2574: a new line on a map whose trains keep right says so; a command from before has nothing. */
    @Test fun aNewLineKeepsRightWhereTrainsDo() {
        for (keepsRight in listOf(true, null)) {
            val plan = A.AutoService(A.NewLine("L", listOf(1, 2), keepsRight = keepsRight), null, emptyList(), 0, 1, S.Language.english)
            val json = C.autoService(plan).encode()
            assertEquals(json, keepsRight == true, "\"keepsRight\":true" in json)
            val read = C.decodeAutoService(C.decode(json).record.obj("autoService")!!)
            assertEquals(keepsRight, read.newLine?.keepsRight)
            val world = Trial(A.Snapshot(emptyList(), emptyList(), emptyList(), emptyMap(), emptyMap(), emptyMap(), 1))
            A.apply(read, world)
            assertEquals(if (keepsRight == true) 1 else null, world.keepingRight)
        }
    }

    private class Trial(
        override var snapshot: A.Snapshot,
        override var balance: Long = 100,
        val runs: Int = 1,
        val attempts: MutableList<A.Placement> = mutableListOf()
    ) : A.World {
        var targets: A.Levels<Long?>? = null
        override fun fork() = Trial(snapshot, balance, runs, attempts)
        override fun pricingCopy() = Trial(snapshot, 1000000, runs, attempts)
        override fun commit(trial: A.World) {
            snapshot = trial.snapshot
            balance = trial.balance
        }
        override fun createLine(name: String, stops: List<Int>): Int {
            val line = A.Line(1, name, stops, listOf(1), A.Journey(1, listOf(A.Leg(0, 1, listOf(2), 1000)), 31))
            snapshot = snapshot.copy(lines = listOf(line))
            return 1
        }
        override fun setTargets(id: Int, targets: A.Levels<Long?>) { this.targets = targets }
        override fun setColor(id: Int, color: Int) = error("Unexpected color")
        override fun setWindow(id: Int, window: A.Window) = error("Unexpected window")
        override fun setFreight(id: Int) = error("Unexpected freight")
        override var runsOnTheRight = false
        var keepingRight: Int? = null
        override fun setKeepsRight(id: Int) { keepingRight = id }
        override fun offers(station: Int) = listOf(A.Offer(1, 1))
        override fun setStops(id: Int, stops: List<Int>) {
            snapshot = snapshot.copy(lines = listOf(snapshot.lines.single().copy(stops = stops)))
        }
        override fun planLoop(edge: Int, distance: Long, left: Boolean) =
            if (left) null else A.Loop(edge, distance - 10, distance + 10, C.Record(emptyMap()))
        override fun build(loop: A.Loop): Int {
            balance -= 7
            if (snapshot.trains[7]?.positioned == true) throw A.TrackReserved(7)
            return 3
        }
        private fun update(train: Int, transform: (A.Train) -> A.Train) {
            snapshot = snapshot.copy(trains = snapshot.trains + (train to transform(snapshot.trains.getValue(train))))
        }
        override fun unassign(train: Int) = update(train) { it.copy(line = null) }
        override fun stopService(train: Int) = update(train) { it.copy(executing = false) }
        override fun unplace(train: Int) = update(train) { it.copy(positioned = false) }
        override fun assign(train: Int, line: Int, pattern: Int?) = update(train) { it.copy(line = line, pattern = pattern) }
        override fun serviceCounts(line: Int, pattern: Int?) = listOf(0, runs, 0)
        override fun place(train: Int, line: Int, where: A.Placement): Boolean {
            attempts.add(where)
            if (where != A.Placement.FAR_END) return false
            update(train) { it.copy(positioned = true) }
            return true
        }
        override fun staffing(id: Int, headway: Long) = A.Staffing("local")
        override fun purchaseCost(type: String?, cars: Int) = cars * 10L
        override fun addTrains(count: Int, type: String?, cars: Int, id: Int, language: S.Language, farEnd: Boolean): Pair<Int, Int> {
            val line = snapshot.lines.single()
            balance -= count * purchaseCost(type, cars)
            val trains = line.trains + (10 until 10 + count)
            snapshot = snapshot.copy(lines = listOf(line.copy(trains = trains, assigned = trains)))
            return 1 to 0
        }
    }

    @Test fun loopTrialRollbackParkingPlacementAndHeadways() {
        val journey = A.Journey(1, listOf(A.Leg(0, 1, listOf(2), 20000)), 31)
        val line = A.Line(1, "R", listOf(1, 2), listOf(1), journey, listOf(7, 8))
        val trains = mapOf(7 to A.Train("A", 2, true, true, 1), 8 to A.Train("B", 3, true, false, 1))
        val s = A.Snapshot(listOf(line), emptyList(), listOf(A.Platform(1, 1, 0, 1000), A.Platform(2, 1, 9000, 11000)),
            mapOf(1 to 20000L), emptyMap(), trains, 250)
        val trial = Trial(s)
        val loop = A.passingLoopPlan(trial, listOf(1), 1, 2)!!
        assertEquals(4990L, loop.start)
        val plan = A.AutoService(null, 1, listOf(loop), 0, 1, S.Language.english)
        val result = A.apply(plan, trial)
        assertEquals(93L, trial.balance)
        assertEquals(listOf("A"), result.parked)
        assertEquals(listOf(1, 3, 2), result.line?.stops)
        assertTrue(trial.attempts.isEmpty())
        val back = Trial(s, runs = 2)
        val moved = A.apply(plan, back)
        assertEquals(listOf("A"), moved.left)
        assertEquals(listOf(A.Placement.START, A.Placement.FAR_END), back.attempts)
        assertTrue(back.snapshot.trains.getValue(7).positioned)
        val blocked = Trial(s.copy(trains = trains + (7 to trains.getValue(7).copy(line = null))))
        assertEquals(A.Feasible(plan.copy(loops = emptyList()), true), A.feasible(plan, blocked))
        assertEquals(100L, blocked.balance)
        val add = Trial(s)
        val outcome = A.apply(plan.copy(trains = 1, cars = 2, service = A.Levels(7, 2, 0)), add)
        assertEquals(A.Levels(11L, 16L, 31L), add.targets)
        assertEquals(1, outcome.held)
        assertEquals(73L, add.balance)
        assertEquals(4, s.autoServiceCars(1))
        assertEquals(2, s.addedTrainCars(line))
    }

    @Test fun lineOpeningDefersCachesAndDoesNotMutateBase() {
        val world = Trial(A.Snapshot(emptyList(), emptyList(), emptyList(), emptyMap(), emptyMap(), emptyMap(), 0))
        val session = A.Session(world, S.Language.english)
        var task: (() -> Unit)? = null
        val stops = listOf(1, 2)
        assertNull(session.lineOpeningPreview(true, stops, 1, "R") { task = it; true })
        requireNotNull(task).invoke()
        assertEquals(A.LineOpeningPreview(10, true, false), session.lineOpeningPreview(true, stops, 1, "R") { error("cached") })
        assertNull(session.lineOpeningPreview(true, stops, 2, "R") { true })
        assertTrue(world.snapshot.lines.isEmpty())
        assertEquals(100L, world.balance)
    }

    private class CommandWorld(base: Trial) : C.World, A.World by base {
        override val management = true
        override val landDemand = false
        val events = mutableListOf<String>()
        var node = 5
        override fun edge(id: Int) = if (id == 1) C.Edge(12, 9, 1000) else null
        override fun gauge(anchor: C.Record) = "1435"
        override fun readGround(points: List<Long>) { events += "ground" }
        override fun buildNode(coordinate: List<Long>) = ++node
        override fun near(x: Long, y: Long, within: Long): Pair<Int, Long> {
            events += "near $x $y $within"
            return 1 to 70L
        }
        override fun split(edge: Int, distance: Long): Int {
            events += "split $edge $distance"
            return ++node
        }
        override fun buildEdge(first: Int, last: Int, stretch: C.Record): Int {
            events += "build $first $last ${stretch.string("gauge")}"
            return last + 10
        }
        override fun removeEdge(id: Int) { events += "edge $id" }
        override fun nodeEmpty(id: Int) = true
        override fun removeNode(id: Int) { events += "node $id" }
        override fun buildStation(name: String, point: List<Long>) = A.Station(4, name, false, true)
        override fun setDemand(station: Int, demand: C.Record) { events += "demand $station" }
        override fun addPlatform(platform: A.Platform) { events += "platform ${platform.edge}" }
        override fun readLand() { events += "land" }
        override fun acquire(acquisition: C.Record) { events += "buy ${acquisition.string("realLine")}" }
        override fun acquiredLine(realLine: String): A.Line? {
            events += "lookup $realLine"
            return null
        }
        override fun level(plan: C.Record) = error("unexpected levelling")
        override fun removePlatform(station: Int, edge: Int, start: Long) = error("unexpected removal")
        override fun extensionGround(platform: A.Platform, start: Long, end: Long) = error("unexpected ground")
        override fun extend(platform: A.Platform, start: Long, end: Long, loop: Boolean) = error("unexpected extension")
        override fun crossover(plan: C.Record, structure: String) = error("unexpected crossover")
        override fun platformTrack(plan: C.Record) = error("unexpected siding")
        override fun depotYard(plan: C.Record) = error("unexpected depot")
        override fun edit(edit: C.Record) = error("unexpected edit")
        override fun doubleChain(main: List<C.Record>, parallel: List<C.Record>, platforms: List<C.Record>) = error("unexpected chain")
        override fun layLiftingTrains(stretches: List<C.Record>) = error("unexpected lift")
        override fun addDepot(plan: C.Record) = error("unexpected depot")
        override fun rebuild(plan: C.Record) = error("unexpected rebuild")
        override fun refresh(plan: C.Record) = error("unexpected refresh")
        override fun buyStation(purchase: C.Record) = error("unexpected purchase")
        override fun island(rebuild: C.Record) = error("unexpected island")
        override fun blueprint(order: C.Record) = error("unexpected blueprint")
    }

    @Test fun commandOrderAndOutcome() {
        val world = CommandWorld(Trial(A.Snapshot(emptyList(), emptyList(), emptyList(), emptyMap(), emptyMap(), emptyMap(), 0)))
        val t = track(1).replace("""{"kind":"node","node":1}""", """{"kind":"track","edge":40,"distance":2}""")
        val chain = C.decode("""{"kind":"buildTrackChain","stretches":[$t,$t]}""")
        assertEquals(C.Track(18, 8), C.apply(chain, world).track)
        assertEquals(listOf("ground", "near 1 2 16", "split 1 70", "build 6 7 1435", "ground", "build 7 8 1435"), world.events)
        world.events.clear()
        C.apply(C.decode("""{"kind":"removeTrack","edge":1}"""), world)
        assertEquals(listOf("edge 1", "node 9", "node 12"), world.events)
        world.events.clear()
        val demand = """{"kind":"office","dailyTrips":200,"hinterland":0}"""
        val addition = C.decode("""{"kind":"addPlatform","name":"A","point":[1,2],"demand":$demand,"edge":1,"startDistance":3,"endDistance":8,"beside":{"edge":2,"startDistance":3,"endDistance":8}}""")
        assertEquals(C.Stretch(1, 3, 8), C.apply(addition, world).stretch)
        assertEquals(listOf("demand 4", "platform 1", "platform 2", "land"), world.events)
        world.events.clear()
        fun buy(id: String) = """{"realLine":"$id","lineName":"$id","pieces":[{"distances":[0.125,12.5]}],"cars":4,"dailyRiders":200,"stops":[],"platforms":[],"trains":[],"runs":[]}"""
        val command = C.decode("""{"kind":"acquireRealLines","acquisitions":[${buy("A")},${buy("B")}]}""")
        assertTrue(command.encode().contains("[0.125,12.5]"))
        C.apply(command, world)
        assertEquals(listOf("buy A", "land", "buy B", "lookup A"), world.events)
    }
}

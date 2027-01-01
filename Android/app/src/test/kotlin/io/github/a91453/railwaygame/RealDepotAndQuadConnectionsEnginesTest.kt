package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineDepotEngine as D
import io.github.a91453.railwaygame.RealLineDepotTraceEngine as T
import io.github.a91453.railwaygame.RealLineQuadConnectionsEngine as Q
import java.io.File
import java.security.MessageDigest
import org.junit.Assert.*
import org.junit.Test

class RealDepotAndQuadConnectionsEnginesTest {
    private val root = generateSequence(File("").absoluteFile) { it.parentFile }.first { it.resolve("Sources/GamePresentation").isDirectory }
    private fun sha(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') }

    @Test fun swiftSources() {
        for ((name, digest) in mapOf(
            "RealLineDepot" to "0301c834a99b665029edd88fa7991b95d19dab21bc1dfeb4212a2d26a5739e3d",
            "RealLineDepotTrace" to "c21dfa5b19a18f1709a800798acec591236895c3ba9817c889d83b07ede65fc9",
            "RealLineQuadConnections" to "89fcace85764fa7d8037d2881d2e188d56dfda4731990072272e2a3a2a4efb81"
        )) assertEquals(name, digest, sha(root.resolve("Sources/GamePresentation/$name.swift").readBytes()))
    }

    private fun data(suffix: String) = root.resolve("tools/kansai-map/quad_jrwest_a$suffix.json").readText()

    @Test fun swift644Sweep() {
        val r = Q.evaluate(data(""), data("_daytime_runs"), data("_connections"))
        val sweep = buildString {
            appendLine(r.diagnostics)
            for ((p, wait, miss) in r.outcomes) appendLine("${p.code}|${p.feeder}|${p.receiver}|$wait|${miss?.reason ?: "-"}")
            for (w in r.locks) appendLine("${w.station}|${w.kind}|${w.key}|${w.start}|${w.end}|${w.train}")
            for (s in D.all) {
                val e = D.extent(s, 8192)
                val f = D.FanLayout.extent(s, 8192)
                appendLine("${s.line}|${s.chinese}|${s.sidings}|${e.first.toInt()}|${D.rounded(f.second)}|${s.fansAwayFromLine}|${s.mayLeaveTheFirstTrack}")
            }
            for (i in -20..120) {
                val t = i/100.0
                appendLine("${D.rounded(T.smooth(t)*1000000)}|${T.isClear(500+t*20)}|${D.rounded(D.climb(t*10000))}")
            }
        }
        assertEquals("135bb206264630fdbdc99553a1285973c472a0a5fe133ed609309e79ea847405", sha(sweep.toByteArray()))
    }

    /** Decision 2298: the same places and answers as Map3DBeitunMainStationTests' (Swift). */
    @Test fun runsOnAlongAnApproachBeforeTheRealLead() {
        fun place(x: Int, y: Int) = D.V(x*64.0, y*64.0)
        val node = T.Node(24.0, 120.0, T.Level.surface)
        val real = listOf(place(100, 0), place(150, 5), place(200, 10), place(260, 10), place(300, 20), place(300, 0), place(40, -3), place(90, 4))
        val trace = T.Trace(1, List(6) { node }, listOf(T.Berth(1, listOf(0, 1, 2, 3, 4)), T.Berth(2, listOf(0, 1, 2, 3, 5)))).withApproach(List(2) { node })
        val end = place(0, 0)
        val way = D.V(1.0, 0.0)
        assertEquals(6 until 8, trace.approachNodes)
        assertEquals(listOf(6, 7, 1, 2).map { real[it] }, T.runOn(trace, real, end, way, 180*64.0))
        assertEquals(listOf(6, 7, 1).map { real[it] }, T.runOn(trace, real, end, way, 150*64.0))
        assertNull("its first switch stands within the loops", T.runOn(trace, real, end, way, 400*64.0))
    }

    private val origin = D.V(100000.0, 100000.0)
    private val from = D.LineNode(D.NodeAt(0, 1), origin, 0, D.V(1.0, 0.0))
    private fun survey(height: Int) = D.Survey({ height.toDouble() }, { en, _ -> en }, { _, _, _ -> emptyList() })

    private fun StringBuilder.emit(result: D.Layout?) {
        if (result == null) {
            appendLine("nil")
            return
        }
        val (pieces, depot) = result
        fun xy(v: D.V) = "${v.x.toLong()}|${v.y.toLong()}"
        appendLine("${depot.name}|${xy(depot.at)}")
        for ((i, at) in depot.platforms.withIndex()) appendLine("${at.piece}|${D.rounded(at.distance*100)}|${depot.length(i)}")
        for (p in pieces) {
            appendLine("${p.start?.piece ?: -1}|${p.start?.node ?: -1}|${p.end?.piece ?: -1}|${p.end?.node ?: -1}")
            for (n in p.nodes) appendLine("${xy(n.plan)}|${n.z}")
            for (c in p.curves) appendLine(if (c == null) "-" else "${xy(c.c1)}|${xy(c.c2)}")
        }
    }

    @Test fun swift644YardGeometry() {
        val sweep = buildString {
            for (s in D.all) emit(D.lay(s, from, 1, 8192, survey(50), origin+D.V(0.0, 100.0)))
            val path = D.Path(listOf(origin, origin+D.V(64000.0, 0.0)))
            for (dy in listOf(0.0, 256.0, 320.0, 640.0, 1280.0)) {
                val real = listOf(origin, origin+D.V(12800.0, 0.0), origin+D.V(38400.0, 0.0),
                    origin+D.V(19200.0, dy), origin+D.V(38400.0, dy))
                val trace = T.Trace(1, real.map { T.Node(0.0, 0.0, T.Level.surface) },
                    listOf(T.Berth(1, listOf(0, 1, 2)), T.Berth(2, listOf(0, 1, 3, 4))))
                for (tandem in listOf(false, true)) for (h in listOf(0, 300, 400)) {
                    emit(T.lay(D.sanxia, trace, real, path, 0.0, from, { 0.0 }, 1, 8192, survey(h),
                        { _, _, _ -> error("No secondary lead or other tracks") }, beyond = true, tandem = tandem))
                }
            }
        }
        assertEquals("864a5d07e8053b97ecfecc7d19c7c35c301c4cf11bd916b06f514f8fc3916dad", sha(sweep.toByteArray()))
    }

    @Test fun branchRulesAndCycles() {
        val layout = Q.layout(data(""))
        val runs = Q.diagram(data("_daytime_runs")).runs
        val hubs = Q.spec(data("_connections")).hubs
        assertEquals(emptyList<Q.LinkProblem>(), Q.linkProblems(Q.jrwestALinks, layout, runs, hubs))
        val link = Q.jrwestALinks.last()
        val problems = Q.linkProblems(Q.jrwestALinks.dropLast(1)+link.copy(gaugeMm = 1435), layout, runs, hubs)
        assertEquals(listOf(Q.Kind.gaugeMismatchThrough), problems.map { it.kind })
        val a = Q.Pair("X", "a", "b", "sameIsland", 60)
        val b = a.copy(feeder = "b", receiver = "a")
        assertEquals(setOf(a, b), Q.waitCycles(listOf(a, b, a.copy(receiver = "c"))))
        val lock = Q.Lock("X", "face", "ED", 1, 10, "a")
        val next = lock.copy(start = 10, end = 12, train = "b")
        assertTrue(Q.conflicts(listOf(lock, next)).isEmpty())
        assertEquals(1, Q.conflicts(listOf(lock, next.copy(start = 9))).size)
    }

    @Test fun secondLeadAndClearance() {
        val p = D.Path(listOf(D.V(0.0, 0.0), D.V(64000.0, 0.0)))
        assertNull(T.placed(D.V(0.0, 1200.0), p, 0.0, 1.0, 1.0))
        assertEquals(T.Placement(null), T.placed(D.V(0.0, 0.0), p, 0.0, 1.0, 1.0))
        val nodes = List(3) { T.Node(0.0, 0.0, T.Level.elevated) }
        val secondary = T.SecondaryLead(2, nodes, 1)
        val real = listOf(D.V(0.0, 0.0), D.V(6400.0, -256.0), D.V(12800.0, 640.0))
        val checked = T.validateSecondaryLead(secondary, p, real, { 0.0 }, { 0.0 })
        assertTrue(checked?.gradeSeparatedCrossing == true)
        val trace = T.Trace(1, nodes, listOf(T.Berth(1, listOf(0, 1, 2)))).with(secondary)
        assertEquals(3..5, trace.secondLeadNodes)
        assertEquals(12, T.groundSamples(trace, real+real, 3200.0).size)
        val track = T.Edge(1, listOf(D.Coordinate(D.V(0.0, -100.0), 0), D.Coordinate(D.V(0.0, 100.0), 0)))
        val others = T.OtherTracks(listOf(track), real)
        for (h in listOf(511L, 512L)) {
            val piece = survey(0).piece(listOf(D.Coordinate(D.V(-100.0, 0.0), h), D.Coordinate(D.V(100.0, 0.0), h)), listOf(null), null)
            assertEquals(if (h == 511L) 1 else 0, others.fouls(listOf(piece)) { a, b, _ -> listOf(a, b) }.size)
        }
    }

    @Test fun slotsAndSurveySelection() {
        val platforms = List(3) { D.PieceAt(it, 0.0) }
        val depot = D.Depot("yard", origin, platforms, 1000, listOf(999, 4048, 7096))
        assertEquals(listOf(1 to 0, 2 to 0, 1 to 1, 2 to 1, 2 to 2), depot.berths(1000).map { it.first.piece to it.second })
        assertEquals(platforms.map { it to null }, depot.copy(lengths = null).berths(1000))
        // Every depot on its real tracks is asked for; only those of the High Speed Rail matter here.
        fun realSite(id: String) = when (id) {
            "thsrWuriOnRealTracks" -> D.thsrWuri.copy(sidings = RealLineDepotTracesTHSREngine.thsrWuri.berths.size)
            "thsrZuoyingOnRealTracks" -> D.thsrZuoying.copy(sidings = RealLineDepotTracesTHSREngine.thsrZuoying.berths.size)
            "thsrYanchaoOnRealTracks" -> D.thsrZuoying.copy(english = "Yanchao Main Workshop", chinese = "燕巢總機廠", sidings = RealLineDepotTracesTHSREngine.thsrYanchao.berths.size)
            else -> D.sanxia
        }
        val catalog = D.Catalog { id -> if (id == "muzhaOnRealTracks") D.muzha.copy(tandem = true) else D.sanxia }
        assertFalse(catalog.bought("trtc:BR", false, false).first().tandem)
        assertTrue(catalog.bought("trtc:BR", false, true).first().tandem)
        assertFalse(catalog.sites("trtc:BR").first().tandem)
        assertTrue(catalog.sites("trtc:BR", true).first().tandem)
        // Decision 2548: Yanchao has no place in D.all, so it comes after the line's own, once, with the switch or without.
        val real = D.Catalog(::realSite)
        for (on in listOf(false, true)) for (blockSections in listOf(false, true)) {
            val sites = real.bought("thsr_sched:THSR", on, blockSections)
            assertEquals(listOf("南港留置線" to 10, "烏日基地" to 10, "左營機廠" to 21, "燕巢總機廠" to 6), sites.map { it.chinese to it.sidings })
        }
        assertEquals(listOf("南港留置線", "烏日基地", "左營機廠"), real.sites("thsr_sched:THSR").map { it.chinese })
        assertEquals(
            listOf("Nangang Sidings", "Wuri Depot", "Zuoying Depot", "Yanchao Main Workshop"),
            real.bought("thsr_sched:THSR", false).map { site -> site.name { english, _ -> english } },
        )
        assertEquals(real.bought("thsr_sched:THSR", false).map { it.chinese }, real.bought("thsr_sched:THSR", false).map { site -> site.name { _, chinese -> chinese } })
        val a = D.coordinate(origin, 0)
        val b = D.coordinate(origin+D.V(2048.0, 0.0), 0)
        assertEquals(listOf(origin+D.V(512.0, 0.0), origin+D.V(1536.0, 0.0)), D.groundCover(a, b, null))
    }

    // Swift 6.4.4 accepts this hold with fixed turn locks. Rechecking the
    // resulting times exposes the missing 90 seconds of turnback time.
    @Test fun swiftTurnbackAfterHold() {
        val spec = Q.spec(data("_connections"))
        val turn = "A49/L_TURN"
        fun train(id: String, arr: Int, dep: Int, origin: String, dest: String, track: String) =
            Q.Run(id, "P", "D", 4, origin, dest, listOf(Q.Call("JR-A49", arr, dep, track, null, track, track)))
        val runs = listOf(
            train("F", 910, 930, "x", "y", "ED"),
            train("A", 960, 1000, "x", turn, "LD"),
            train("B", 1420, 1460, turn, "y", "LU"),
            train("C", 2960, 3000, "x", turn, "LD"),
            train("D", 3420, 3460, turn, "y", "LU"),
        )
        val pair = Q.Pair("JR-A49", "F", "A", "crossIsland", 180)
        val fixed = Q.turnLocks(runs, spec.resources)
        val report = Q.schedule(runs, listOf(pair), emptyMap(), spec, fixed, emptyMap())
        assertEquals(1, report.achieved)
        assertTrue(report.conflicts.isEmpty())
        assertEquals(1090, report.runs[1].calls.single().depSec)
        val error = assertThrows(Q.ContractError::class.java) { Q.turnLocks(report.runs, spec.resources) }
        assertEquals("B8: turnback not ready", error.message)
    }
}

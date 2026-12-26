package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineDepotTracesEngine as Depot
import io.github.a91453.railwaygame.RealWorldDemoGroundEngine as Ground
import io.github.a91453.railwaygame.TokyoWave12WiringSpecEngine as Tokyo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.security.MessageDigest

/** Decision 2210. Swift 6.4.4, unmodified debug GamePresentation module.
 * Each sweep joins UTF-8 fields with LF, no trailing LF. Doubles use UInt64 bitPattern.
 */
class DepotTracesGroundAndTokyoEnginesTest {
    private fun sha(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') }
    private fun Double.bits() = toRawBits().toULong().toString()
    private fun sweep(expected: String, fields: List<String>) =
        assertEquals(expected, sha(fields.joinToString("\n").toByteArray()))

    @Test fun swiftSources() {
        val root = generateSequence(File("").absoluteFile) { it.parentFile }
            .first { it.resolve("Sources/GamePresentation").isDirectory }.resolve("Sources/GamePresentation")
        for ((name, hash) in mapOf(
            "RealLineDepotTraces" to "4514bcc1ed5c2877e61905e73a4e8148d36e6edb2b13807d436b1f0613b88913",
            "RealWorldDemoGround" to "63f12bd12cfe4acaa10a78d5ea70d2b9a1f8d54720213c8906b1d1cb68b9eaeb",
            "TokyoWave12WiringSpec" to "e709fffd15a81818635813e40d75c1bababd128046053677ff1d9a545be49fa1",
        )) assertEquals(name, hash, sha(root.resolve("$name.swift").readBytes()))
    }

    @Test fun depotSweep() {
        val rows = mutableListOf<String>()
        for (s in Depot.sites) {
            val t = s.traced
            rows += listOf(s.line, s.english, s.chinese, s.junction.latitude.bits(), s.junction.longitude.bits(),
                s.sidings.toString(), s.beyond ?: "-", s.compact.toString(), s.stablesFor ?: "-", (s.sidingCars ?: -1).toString(),
                s.standsClearOfItsCrossover.toString(), s.tandem.toString(), t.root.toString())
            for (n in t.nodes) rows += "${n.latitude.bits()}|${n.longitude.bits()}|${n.level}"
            for (b in t.berths) {
                assertTrue(b.nodes.all { it in t.nodes.indices })
                rows += "${b.way}|${b.nodes.joinToString(",")}"
            }
        }
        sweep("5d451adcde5a0655295f53cf3843a9cf01808451a47094564b51c216eed2df96", rows)
    }

    @Test fun tokyoSweep() {
        val rows = mutableListOf<String>()
        for (l in Tokyo.lines) {
            rows += listOf(l.id, l.wave.toString(), l.jaName, l.topology.name, l.branchJoins ?: "-", l.joins ?: "-",
                l.peakHeadwayMinutes.bits(), l.offpeakHeadwayMinutes.bits(), checkNotNull(l.traction).rawValue)
            for (s in l.allStations) rows += listOf(s.code, s.jaName, s.hiraganaReading, s.ttsRisk.name,
                s.canonicalStationKey, s.zhKey ?: "-", s.enName ?: "-")
            for (s in l.rollingStock) rows += listOf(s.series, s.cars.joinToString(","), s.maxKmh.toString())
        }
        for (v in Tokyo.VoiceKey.wave12) rows += listOf(v.key, v.reading, v.risk.name, v.writtenTextJa,
            v.rows.joinToString(","), v.hubs.joinToString(","))
        for (h in Tokyo.interchanges) rows += listOf(h.id, h.jaName, h.members.joinToString(","))
        for (t in Tokyo.through) rows += listOf(t.node, t.peer, t.hub)
        for (s in Tokyo.plateau) {
            rows += listOf(s.id, s.nameJa, s.nameZh, s.nameEn, s.hub ?: "-", s.checklistItems.toString())
            for (o in s.landmarkOptions) rows += listOf(o.railHeightM.bits(), o.suppressesPlatforms,
                (o.keepsBelowM ?: -1.0).bits(), o.condition ?: "-")
        }
        for (a in Tokyo.pending) rows += listOf(a.scope, a.field, a.resolveWhen)
        for (a in Tokyo.TractionClass.entries) for (b in Tokyo.TractionClass.entries)
            rows += a.mismatches(b).joinToString(",")
        rows += Tokyo.WiringChecker().problems().size.toString()
        sweep("5cf5c0080bd811e7fef3b14fc839b17c4c443bdfaddd8f642726f49ad861fd0d", rows)
    }

    @Test fun groundSweep() {
        val rows = mutableListOf<String>()
        for (n in 0 until 128) {
            val d = (0..120).map { it * 512.0 }
            val g = d.indices.map { ((it * 37 + n * 13) % 31 * (n % 7 + 1) * 9 - 340).toDouble() }
            val wet = d.indices.map { (n % 4 != 0 && it in 40..44) || (n % 5 == 0 && it == 92) }
            val level = Ground.Level(5120.0..8192.0, -128.0, 256.0, staysUnder = n % 3 == 0, firm = n % 7 == 0)
            val end = Ground.Level(55296.0..57344.0, if (n % 9 == 0) 9000.0 else n * 5.0)
            val c = Ground.Carried(14336.0..33280.0, if (n % 3 == 0) Ground.Kind.bridge else Ground.Kind.tunnel,
                rail = if (n % 11 == 0) 125.0 else null)
            val r = Ground.trackRise(Ground.Asked(d, g, wet, listOf(level, end),
                carried = if (n % 8 == 0) emptyList() else listOf(c), sunk = n % 2 == 0, smooth = n % 4 >= 2,
                taut = n % 5 < 2, held = listOf(36000.0..38000.0), gentler = listOf(Ground.Gentler(9000.0..14800.0, 0.4))))
            if (r == null) {
                rows += "nil"
                continue
            }
            rows += r.heights.map { it.bits() }
            for (x in listOf(-1.0, 5230.0, 20123.0, 36666.0, 61600.0)) rows += listOf(r.height(x).bits(),
                r.node(x).toString(), r.allowsNode(x).toString(), r.allowsDeepNode(x).toString(), r.fits(0.0, x).toString())
        }
        sweep("fdc5fe119ce21d6994b815da718200cc4372e60f14a84269200bba9d3103616e", rows)
    }

    /** Decision 2254: the high-speed stations held at their real heights, and the unbought line's climb to them. */
    @Test fun highSpeedStationSweep() {
        val rows = mutableListOf<String>()
        for (n in 0 until 64) {
            val d = (0..1500).map { it * 512.0 }
            val g = d.indices.map { ((it * 37 + n * 13) % 31 * (n % 7 + 1) - 340).toDouble() }
            val station = HighSpeedStationHeights.stations[n % 7]
            val middle = 384000.0 + n * 100
            val half = HighSpeedStationHeights.level * Ground.metre
            val stand = Ground.Stand(middle - half..middle + half, middle, station.track * Ground.metre)
            val level = Ground.Level(middle - 13120..middle + 13120, 640.0 + n * 8, 1664.0)
            val deck = Ground.Carried(576000.0..640000.0, Ground.Kind.bridge, rail = 500.0)
            val r = Ground.trackRise(Ground.Asked(d, g, d.map { false }, listOf(level),
                carried = listOf(Ground.Carried(0.0..768000.0, Ground.Kind.bridge, stands = listOf(stand))) +
                    if (n % 4 == 0) listOf(deck) else emptyList(),
                smooth = true, taut = n % 3 > 0))
            if (r == null) {
                rows += "nil"
                continue
            }
            rows += r.heights.map { it.bits() }
            rows += r.height(middle).bits()
        }
        for (station in HighSpeedStationHeights.stations) {
            rows += listOf(station.name, station.latitude.bits(), station.longitude.bits(), station.track.bits())
            for (x in 0..200) rows += HighSpeedStationHeights.raised(8.0, listOf(x * 8.0 to station.track, 1600 - x * 8.0 to 17.55)).bits()
        }
        sweep("ba6915035507592384c55d84d20b7430e61811e38af6f34919cb8aa1de394a65", rows)
    }

    @Test fun wiringFailures() {
        val checker = Tokyo.WiringChecker()
        assertEquals(emptyList<Tokyo.Problem>(), checker.problems())
        val broken = checker.copy(
            traction = checker.traction + ("keisei:KS" to Tokyo.TractionClass.standardThirdRail600),
            pending = checker.pending.filterNot { it.field == "zh" },
            announcerJapanese = mapOf("東京" to "きょうと"),
            through = checker.through + checker.through.first(),
        ).problems()
        assertTrue(Tokyo.Problem("throughIncompatible", "A20>keisei:KS45") in broken)
        assertTrue(Tokyo.Problem("throughBroken", "KK00>A07") in broken)
        assertTrue(Tokyo.Problem("pendingBroken", "stations|zh") in broken)
        assertTrue(Tokyo.Problem("announcerConflict", "東京") in broken)
        assertEquals(listOf("か", "ー", "ぴん"), Tokyo.VoiceKey.writtenKana("カケー山ピン"))
        assertEquals(listOf(listOf("metro:M", "toei:A")),
            Tokyo.Traction.gaugeOnlyBlindSpots(listOf("metro:M", "unknown", "toei:A")))
    }

    @Test fun levelEndsReplaceNearbySamplesAndTiesRoundAwayFromZero() {
        assertEquals(listOf(0.0, 512.25, 700.0, 1024.0),
            Ground.samples(1024.0, listOf(Ground.Level(512.25..700.0, 0.0))))
        val r = Ground.TrackRise(listOf(0.0, 1.0), listOf(-1.5, 1.5), listOf(0.0, 0.0), emptyList())
        assertEquals(-2L, r.node(0.0))
        assertEquals(2L, r.node(1.0))
    }

    // Straight projected paths isolate the demo's layout rules from WorldPath smoothing.
    private class Straight(override val length: Double) : Ground.WorldPath {
        override fun point(at: Double) = Ground.Point(at, 0.0)
        override fun project(point: Ground.Point) = point.x
        override fun points(from: Double, to: Double) = listOf(point(from), point(to))
        override fun offset(from: Double, to: Double, by: Double, ramp: Double) = Straight(to - from)
    }

    private object FlatPlanner : Ground.Planner {
        override val mapped = false
        override fun groundHeight(point: Ground.Position) = 0L
        override fun isWater(point: Ground.Position) = error("Unmapped terrain")
        override fun shortBridges(carried: List<Ground.Carried>, length: Double, forced: List<Double>,
            keepOut: List<ClosedFloatingPointRange<Double>>, rise: Ground.TrackRise) = emptyList<ClosedFloatingPointRange<Double>>()
        override fun plan(request: Ground.PlanRequest) = object : Ground.TrackPlan {
            override val path = request.path
            override val distances = request.forced.distinct().sorted()
            override val heights = distances.map(request.rise::node)
            override val edgeCount = distances.size - 1
            override fun node(at: Double): Ground.Node {
                check(at in distances)
                return Ground.Node(path.point(at).plan(), Ground.Point(1.0, 0.0))
            }
        }
    }

    @Test fun demoLoopsOvernightAndTimetable() {
        val path = Straight(10000 * Ground.metre)
        val stops = listOf("七堵 八堵 暖暖 四腳亭 瑞芳 猴硐 三貂嶺 牡丹", "三坑 基隆", "大華 十分 望古 嶺腳 平溪 菁桐", "海科館 八斗子")
            .flatMap { group -> group.split(" ").mapIndexed { i, name ->
                Ground.Stop("tra_sched|$name", name, path.point((i + 1) * 1000 * Ground.metre))
            } }
        val railways = Ground.Railways(listOf("縱貫線北段", "宜蘭線", "平溪線", "深澳線").map { it to path }, stops, { path })
        val routes = Ground.GroundRoutes(railways)
        assertEquals(4 * 313 * 4, routes.groundPoints.size)
        val layout = Ground.GroundLayout(routes, FlatPlanner)
        assertEquals(12, layout.pieces.size)
        assertEquals(27, layout.platforms.size)
        assertEquals(listOf(2, 2, 1, 1), layout.services.map { it.starts.size })
        assertEquals(listOf(false, false), layout.services[1].starts.map { it.forward })
        assertEquals(7, layout.services.last().platforms["tra_sched|八堵"])

        val run = Ground.Run(listOf(Ground.Call("十分", 12, 16), Ground.Call("瑞芳", 20, 25)), listOf(0, 2, 6))
        val real = Ground.RealRuns(mapOf("瑞芳" to 2, "十分" to 1), listOf("瑞芳", "十分"), listOf(run))
        val scheduled = Ground.GroundLayout(Ground.GroundRoutes(railways.copy(pingxiRuns = real)), FlatPlanner)
        assertEquals(13, scheduled.pieces.size)
        assertEquals(listOf(3, 1, 1), scheduled.services.map { it.starts.size })
        val pingxi = scheduled.services.first()
        assertEquals(7, pingxi.platforms["tra_sched|瑞芳"])
        assertEquals(listOf(11, 7, 7), pingxi.starts.map { it.piece })
        assertEquals(Ground.LineRun(1, 0, listOf(12L to 16L, 20L to 25L), 69), pingxi.runs.single())
    }

    @Test fun swiftCoalescesTwoPointLevelsWithinHalfAUnit() {
        // Swift 6.4.4 drops the first sample but still returns its pinned height.
        val rise = checkNotNull(Ground.trackRise(Straight(1024.0), { 0.0 }, { false }, listOf(
            Ground.Level(512.1..512.1, 1000.0), Ground.Level(512.4..512.4, 0.0),
        )))
        assertEquals(listOf(0.0, 512.4, 1024.0), rise.distances)
        assertEquals(listOf(0.0, 0.0, 0.0), rise.heights)
        assertEquals(1000.0, rise.height(512.1), 0.0)
        assertTrue(rise.fits(0.0, 1024.0))
    }
}

package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.RealBranchLine
import io.github.a91453.railwaygame.RealLineAcquisitionEngineTest.FlatMap
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import io.github.a91453.railwaygame.RealLineAcquisitionBuild as Build
import io.github.a91453.railwaygame.RealLineAcquisitionPlanning as Planning
import io.github.a91453.railwaygame.RealLineDepotEngine as Depot

/**
 * Decision 2214: Taiwan Railway's six branch lines as iOS's `RealLineAcquisitionTests` buys them,
 * from the repository's own stations, shapes and timetables (`tra.json`, `tra_branch_runs.json`),
 * on level ground. This checks the rules; the lines the app sells are AndroidRealLineSourceTest's.
 */
class RealLineAcquisitionRealDataTest {
    private companion object {
        val folder: File = generateSequence(File("").absoluteFile) { it.parentFile }
            .map { it.resolve("RailwayGameApp/Resources/RealRailways") }.first { it.isDirectory }
        val lines by lazy { read("tra.json", "id") }
        val runs by lazy { read("tra_branch_runs.json", "network") }

        fun read(name: String, key: String) =
            (StyleJson.parse(folder.resolve(name).readText()) as Map<*, *>)["lines"].list.associateBy { it[key].text }
        operator fun Any?.get(key: String): Any? = (this as Map<*, *>).getOrDefault(key as Any?, null)
        val Any?.list get() = this as List<*>
        val Any?.text get() = this as String
        val Any?.number get() = (this as StyleJsonNumber).text.toDouble()
        val Any?.long get() = (this as StyleJsonNumber).text.toLong()
        fun Any?.counts() = (this as Map<*, *>).entries.associate { it.key.text to it.value.long.toInt() }
    }

    private fun line(network: String, english: String, chinese: String) =
        RealBranchLine(network, english, chinese, runs.getValue(network)["stops"].list.map { it.text })

    private val pingxi = line("PINGXI", "Pingxi Line", "平溪線")
    private val all = listOf(
        pingxi, line("SHENAO", "Shen'ao Line", "深澳線"), line("JIJI", "Jiji Line", "集集線"),
        line("NEIWAN", "Neiwan Line", "內灣線"), line("LIUJIA", "Liujia Line", "六家線"), line("SHALUN", "Shalun Line", "沙崙線"),
    )

    private fun geography(line: RealBranchLine): Planning.Geography {
        val drawn = lines.getValue(line.network)
        val file = runs.getValue(line.network)
        val tracks = file["tracks"].counts()
        val calls = file["runs"].list.map { run ->
            val calls = run["calls"].list.map { it.list }
            fun stop(call: List<*>) = line.stops.indexOf(call[0].text).also { check(it >= 0) }
            Planning.Call(
                LineRunsEngine.LineRun(
                    stop(calls.first()), stop(calls.last()), calls.map { LineRunsEngine.LineRunTime(it[1].long, it[2].long) },
                    days = run["days"].list.fold(0) { days, day -> days or (1 shl day.long.toInt()) },
                ),
                run["positioning"] == true, run["train"].text, run["type"].text,
            )
        }
        return Planning.Geography(
            drawn["stations"].list.filter { it["name"].text in line.stops }.associate {
                val name = it["name"].text
                name to Planning.GeographicStop(Depot.Geo(it["lat"].number, it["lon"].number), tracks.getValue(name), name)
            },
            drawn["shape"].list.map { Depot.Geo(it.list[0].number, it.list[1].number) },
            Planning.Timetable(calls, file["overnight"].counts(), line.stops.associateWith { 100L }),
            line.english, { "${line.english} $it" }, { StationDemand(SubsidiaryDemandKind.RESIDENTIAL, 100) }, { 0.0 }, { false },
        )
    }

    private fun game(line: RealBranchLine): GameWorld {
        val points = geography(line).stations.values.map { it.point }
        val world = GameWorld(CatalogWorldBounds(1L shl 22, 1L shl 22), GameEconomy(Money(100_000_000_000)))
        world.geoAnchor = GeoAnchor.create(
            (points.map { it.latitude }.average() * 10_000_000).toLong(), (points.map { it.longitude }.average() * 10_000_000).toLong(),
        )
        return world
    }

    private fun buy(world: GameWorld, offer: Planning.Offer): Build.Purchase {
        val plan = requireNotNull(offer.acquisition) { "${offer.line.id}: ${offer.problem} ${offer.error}" }
        return when (val built = Build.build(plan, world, FlatMap)) {
            is GameErrorOutcome.Done -> built.value
            is GameErrorOutcome.Refused -> error("${offer.line.id}: ${built.error}")
        }
    }

    @Test fun everyBranchLineIsBoughtWithItsRealStationsTrainsAndRuns() {
        for (line in all) {
            val world = game(line)
            val before = world.deepCopy()
            val offer = Planning.offer(world, line, FlatMap, geography(line))
            val built = buy(world, offer)
            val after = built.world
            assertEquals(line.id, before, world)
            assertEquals(line.id, offer.price, built.price)
            assertEquals(line.id, world.economy.balance - built.price.total, after.economy.balance)
            val owned = after.acquisitions.single()
            assertEquals(line.id, owned.realLine)
            val service = after.lines.single { it.id.rawValue == owned.line }
            val names = service.stops.map { stop -> after.stations.first { it.id == stop }.name }
            assertTrue("$names", names == line.stops || names == line.stops.reversed())
            assertEquals(line.id, runs.getValue(line.network)["runs"].list.size, service.runs.size)
            assertEquals(line.id, runs.getValue(line.network)["overnight"].counts().values.sum(), after.trains.size)
            val tracks = runs.getValue(line.network)["tracks"].counts()
            for (station in after.stations) {
                assertEquals("${line.id} ${station.name}", tracks[station.name], after.network.platforms.count { it.station == station.id.rawValue })
            }
            assertNull(line.id, GameWorldCodableEngine.invariantViolation(after))
            val text = SavedGameEngine.encodeToString(SavedGameEngine.SavedGame(after)) { GameWorldCodableEngine.encodeToJson(it) }
            assertEquals(line.id, after.acquisitions, requireNotNull(RealLineHandover.open(text.encodeToByteArray())).world.acquisitions)
        }
    }

    /** `testOfTheBranchLinesOnlyShalunEndsAtItsPlatforms` (decision 2273): the answer is iOS's. */
    @Test fun ofTheBranchLinesOnlyShalunEndsAtItsPlatforms() {
        val ends = all.flatMap { line -> line.stops.filter { line.endsAtItsPlatforms(it) }.map { "${line.id} $it" } }
        assertEquals(listOf("tra:SHALUN 沙崙"), ends)
    }

    /** `testThePingxiLineIsBoughtAgainAfterItIsRemoved` (decision 528) and `testRemovingALineBoughtSellsItsTrains`. */
    @Test fun thePingxiLineIsBoughtAgainAfterItIsRemoved() {
        val world = game(pingxi)
        val first = Planning.offer(world, pingxi, FlatMap, geography(pingxi))
        val left = buy(world, first).world
        assertEquals(Planning.Problem.OWNED, Planning.offer(left, pingxi, FlatMap, geography(pingxi)).problem)
        val trains = left.trains.map { it.id }
        assertEquals(3, trains.size)
        assertNull(RealLineAcquisitionRebuild.left(left, pingxi))
        val proceeds = trains.fold(left.economy.balance) { sum, id -> sum + GameWorldEngine.trainSaleQuote(left, id) }
        assertEquals(GameErrorOutcome.Done(Unit), GameWorldOperationsEngine.removeLine(left, left.lines.single().id))
        for (id in trains) {
            assertEquals(GameErrorOutcome.Done(Unit), GameWorldOperationsEngine.unplaceTrain(left, id))
            assertEquals(GameErrorOutcome.Done(Unit), GameWorldOperationsEngine.sellTrain(left, id))
        }
        assertEquals(proceeds, left.economy.balance)
        assertTrue(left.acquisitions.isEmpty())
        val all = requireNotNull(RealLineAcquisitionRebuild.left(left, pingxi))
        assertEquals(left.network.edges.map { it.id }.toSet(), all.own.toSet())
        // What another line of the company's runs over is not taken up.
        val shared = left.deepCopy()
        val calls = listOf("十分", "平溪").map { name -> shared.stations.first { it.name == name }.id }
        assertTrue(GameWorldOperationsEngine.createLine(shared, "Own", calls) is GameErrorOutcome.Done)
        val used = RealLineAcquisitionRebuild.edgesInUse(shared)
        assertTrue(shared.network.platforms.filter { it.station in calls.map { id -> id.rawValue } }.all { it.edge in used })
        assertEquals(all.own.toSet() - used, requireNotNull(RealLineAcquisitionRebuild.left(shared, pingxi)).own.toSet())
        assertTrue(used.isNotEmpty() && used.size < all.own.size)

        val again = Planning.offer(left, pingxi, FlatMap, geography(pingxi))
        assertNotNull("${again.problem} ${again.error}", again.acquisition?.clearing)
        assertEquals(first.price?.riders, again.price?.riders)
        assertEquals(first.price?.trains, again.price?.trains)
        assertTrue(requireNotNull(again.price).building.amount < requireNotNull(first.price).building.amount)
        val bought = buy(left, again).world
        assertEquals(1, bought.lines.size)
        assertEquals(7, bought.stations.size)
        assertEquals(pingxi.id, bought.acquisitions.single().realLine)
    }
}

package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1950: how full the trains are on each stretch, read a little at a time. */
class NetworkPassengerLoadTest {
    private class Game : NetworkAnalysisSource {
        val places = LinkedHashMap<Long, TrainPlace>()
        val loads = HashMap<Int, List<TrainLoad>>()
        val lines = HashMap<Int, LoadLine>()
        val closed = HashSet<Int>()
        var arrivalsAsked = 0
        var stationsAsked = 0

        override fun train(id: Long) = places[id]
        override fun arrivals(station: Int): List<TrainLoad> {
            arrivalsAsked += 1
            return loads[station].orEmpty()
        }
        override fun isClosed(station: Int): Boolean {
            stationsAsked += 1
            return station in closed
        }
        override fun line(index: Int) = lines[index]
    }

    private val line = LoadLine(listOf(0, 1, 2, 3, 4), isRing = false, isFreight = false)
    private val ring = LoadLine(listOf(0, 1, 2, 3, 4, 5), isRing = true, isFreight = false)

    /** Steps until a round is done; what it published. */
    private fun NetworkAnalysisReader.round(
        game: Game,
        seconds: Long,
        layer: NetworkOverviewLayer = NetworkOverviewLayer.PASSENGER_LOAD,
        stations: List<Int> = emptyList(),
    ): NetworkAnalysis? {
        repeat(NetworkAnalysisReader.REST_STEPS + 1) {
            step(layer, seconds, { game.places.keys.toList() }, stations, { true })?.let { return it }
        }
        return null
    }

    @Test
    fun anExpressRidesEveryStretchItPasses_eitherWay() {
        assertEquals(listOf(1 to 2, 2 to 3, 3 to 4), sectionsAlong(line, 1, 4))
        assertEquals(listOf(4 to 3, 3 to 2), sectionsAlong(line, 4, 2))
        assertEquals(emptyList<Pair<Int, Int>>(), sectionsAlong(line, 2, 2))
        assertEquals("not on the line", listOf(1 to 9), sectionsAlong(line, 1, 9))
        assertEquals(listOf(0 to 9), sectionsAlong(line.copy(stops = emptyList()), 0, 9))
    }

    @Test
    fun aRingGoesTheShorterWayRound_overItsFirstStop() {
        assertEquals(listOf(5 to 0, 0 to 1), sectionsAlong(ring, 5, 1))
        assertEquals(listOf(1 to 0, 0 to 5), sectionsAlong(ring, 1, 5))
        assertEquals(listOf(2 to 3), sectionsAlong(ring, 2, 3))
    }

    @Test
    fun aLineThatPassesAStopTwice_takesTheNearerOfTheTwo() {
        val twice = line.copy(stops = listOf(0, 1, 2, 3, 1, 5))
        assertEquals(listOf(1 to 5), sectionsAlong(twice, 1, 5))
        assertEquals(listOf(3 to 1), sectionsAlong(twice, 3, 1))
    }

    @Test
    fun longerTrainsCountForMore_andTheFullestIsLast() {
        val game = Game()
        game.lines[0] = line
        game.places[1] = TrainPlace(0, 0, 1)
        game.places[2] = TrainPlace(0, 0, 1)
        game.places[3] = TrainPlace(0, 1, 0)
        game.loads[1] = listOf(TrainLoad(1, 1200, 9), TrainLoad(2, 200, 3))
        game.loads[0] = listOf(TrainLoad(3, 100, 3), TrainLoad(1, 1200, 9))
        val read = NetworkAnalysisReader(game).round(game, 0)
        assertEquals(listOf(SectionLoad(1, 0, 100), SectionLoad(0, 1, 950)), read?.loads)
    }

    @Test
    fun aLittleOverFull_isOver() {
        val game = Game()
        game.lines[0] = line
        game.places[1] = TrainPlace(0, 0, 1)
        game.places[2] = TrainPlace(0, 0, 1)
        game.loads[1] = listOf(TrainLoad(1, 1001, 1), TrainLoad(2, 1000, 5))
        assertTrue(NetworkAnalysisReader(game).round(game, 0)!!.loads.single().isOver)
    }

    @Test
    fun freight_depotRunsAndStandingTrains_areLeftOut() {
        val game = Game()
        game.lines[0] = line
        game.lines[1] = line.copy(isFreight = true)
        game.places[1] = TrainPlace(1, 0, 1)
        game.places[2] = TrainPlace(0, -1, 1)
        game.places[3] = TrainPlace(0, 1, -1)
        game.places[4] = TrainPlace(0, 1, 1)
        game.places[5] = TrainPlace(7, 0, 1)
        game.loads[1] = (1L..5L).map { TrainLoad(it, 500, 4) }
        assertNull(NetworkAnalysisReader(game).round(game, 0))
        assertEquals(0, game.arrivalsAsked)
    }

    @Test
    fun aStretchKeepsItsTrainsForAnHour() {
        val game = Game()
        game.lines[0] = line
        game.places[1] = TrainPlace(0, 0, 1)
        game.loads[1] = listOf(TrainLoad(1, 400, 4))
        game.loads[2] = listOf(TrainLoad(1, 600, 4))
        val reader = NetworkAnalysisReader(game)
        assertEquals(listOf(SectionLoad(0, 1, 400)), reader.round(game, 0)?.loads)
        game.places[1] = TrainPlace(0, 1, 2)
        assertEquals(listOf(SectionLoad(0, 1, 400), SectionLoad(1, 2, 600)), reader.round(game, 120)?.loads)
        game.places.clear()
        assertNull("nothing new", reader.round(game, 3_600))
        assertEquals(listOf(SectionLoad(1, 2, 600)), reader.round(game, 3_601)?.loads)
        assertEquals(emptyList<SectionLoad>(), reader.round(game, 10_000)?.loads)
    }

    @Test
    fun anotherWorldOrAnEarlierHour_forgetsWhatWasSeen() {
        val game = Game()
        game.lines[0] = line
        game.places[1] = TrainPlace(0, 0, 1)
        game.loads[1] = listOf(TrainLoad(1, 400, 4))
        val reader = NetworkAnalysisReader(game)
        reader.round(game, 5_000)
        game.places.clear()
        assertEquals(emptyList<SectionLoad>(), reader.round(game, 4_000)?.loads)
        game.places[1] = TrainPlace(0, 0, 1)
        assertEquals(1, reader.round(game, 4_100)?.loads?.size)
        reader.clear()
        game.places.clear()
        assertNull(reader.round(game, 4_100))
    }

    @Test
    fun oneAnswerServesEveryTrainThatCallsThere() {
        val game = Game()
        game.lines[0] = line
        for (id in 1L..4L) game.places[id] = TrainPlace(0, id.toInt() - 1, id.toInt())
        game.loads[1] = (1L..4L).map { TrainLoad(it, 100 * it, 4) }
        assertEquals(4, NetworkAnalysisReader(game).round(game, 0)?.loads?.size)
        assertEquals(1, game.arrivalsAsked)
    }

    @Test
    fun withNoTimeLeft_eachStepAsksOneThing_andTheRoundStillEnds() {
        val game = Game()
        game.lines[0] = line
        for (id in 1L..4L) {
            game.places[id] = TrainPlace(0, id.toInt() - 1, id.toInt())
            game.loads[id.toInt()] = listOf(TrainLoad(id, 100, 4))
        }
        val reader = NetworkAnalysisReader(game)
        var steps = 0
        var read: NetworkAnalysis? = null
        while (read == null && steps < 50) {
            val before = game.arrivalsAsked
            read = reader.step(NetworkOverviewLayer.PASSENGER_LOAD, 0, { game.places.keys.toList() }, emptyList(), { false })
            steps += 1
            assertTrue(game.arrivalsAsked - before <= 1)
        }
        assertEquals(4, read?.loads?.size)
        assertEquals(8, steps)
        // Then it rests before it asks again.
        repeat(NetworkAnalysisReader.REST_STEPS) { reader.round(game, 0) }
    }

    @Test
    fun closedStationsAreFound_andReadAgainOnlyAfterARest() {
        val game = Game()
        game.closed += 3
        val reader = NetworkAnalysisReader(game)
        val stations = listOf(1, 2, 3)
        fun step() = reader.step(NetworkOverviewLayer.COVERAGE, 0, { emptyList() }, stations, { true })
        assertEquals(setOf(3), step()?.closedStations)
        assertEquals(3, game.stationsAsked)
        repeat(NetworkAnalysisReader.REST_STEPS) { assertNull(step()) }
        assertEquals(3, game.stationsAsked)
        game.closed.clear()
        assertEquals(emptySet<Int>(), step()?.closedStations)
        // The population layer asks the game nothing.
        assertNull(reader.step(NetworkOverviewLayer.POPULATION, 0, { error("asked") }, stations, { true }))
        // Another layer does not wait for this one's rest.
        game.lines[0] = line
        game.places[1] = TrainPlace(0, 0, 1)
        game.loads[1] = listOf(TrainLoad(1, 400, 4))
        val load = reader.step(NetworkOverviewLayer.PASSENGER_LOAD, 0, { listOf(1L) }, stations, { true })
        assertEquals(1, load?.loads?.size)
        assertEquals("kept for when the layer comes back", emptySet<Int>(), load?.closedStations)
    }

    @Test
    fun eachWayIsDrawnToItsOwnLeft() {
        // East on the screen: left is up.
        assertEquals(LoadStroke(0.0, -2.0, 10.0, -2.0), loadStroke(0.0, 0.0, 10.0, 0.0, 2.0))
        assertEquals(LoadStroke(10.0, 2.0, 0.0, 2.0), loadStroke(10.0, 0.0, 0.0, 0.0, 2.0))
        assertEquals(LoadStroke(3.0, 4.0, 3.0, 4.0), loadStroke(3.0, 4.0, 3.0, 4.0, 2.0))
    }
}

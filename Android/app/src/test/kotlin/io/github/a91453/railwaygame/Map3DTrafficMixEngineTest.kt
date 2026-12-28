package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Lane
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Path
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.SpecialKind
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.StreetModel
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Streets
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.SignalRoad
import io.github.a91453.railwaygame.Map3DStreetStopsEngine.Stop
import io.github.a91453.railwaygame.Map3DTrafficMixEngine.TrafficArea
import io.github.a91453.railwaygame.Map3DTrafficMixEngine.TrafficKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2343: what drives on each place's streets is what the table says. */
class Map3DTrafficMixEngineTest {
    private val straight = Path(floatArrayOf(0f, 0f, 0f, 2_000f, 0f, 0f))

    private fun lane(
        area: TrafficArea, seed: Int, half: Float = 5.5f, perHundred: Float = 4f, scooters: Boolean = true, buses: Boolean = true, stops: List<Stop> = emptyList(),
    ) = Lane(straight, half, twoWay = true, speed = 11f, perHundred, scooters, seed * 1_009, seed * 9_176 + 4, buses, area, stops)

    /** The brief's rows: taxis, cars with the kei ones, SUVs, vans and light trucks with the minibuses, lorries, buses, motorcycles. */
    private val groups = listOf(
        listOf(TrafficKind.TAXI), listOf(TrafficKind.SALOON, TrafficKind.KEI_WAGON), listOf(TrafficKind.SUV),
        listOf(TrafficKind.VAN, TrafficKind.KEI_TRUCK, TrafficKind.MINIBUS), listOf(TrafficKind.HEAVY_TRUCK), listOf(TrafficKind.BUS), listOf(TrafficKind.SCOOTER),
    )
    private val wanted = mapOf(
        TrafficArea.TAIPEI to listOf(7f, 21f, 14f, 7f, 2f, 3f, 46f),
        TrafficArea.TAIWAN to listOf(2f, 17f, 13f, 7f, 2f, 2f, 57f),
        TrafficArea.KANSAI to listOf(6f, 44f, 14f, 18f, 12f, 3f, 3f),
        TrafficArea.KYUSHU to listOf(3f, 46f, 14f, 19f, 13f, 2f, 3f),
        TrafficArea.HONG_KONG to listOf(17f, 38f, 15f, 17f, 3f, 6f, 4f),
        TrafficArea.FINLAND to listOf(3f, 48f, 30f, 11f, 6f, 2f, 0f),
        TrafficArea.FINLAND_SUMMER to listOf(3f, 46f, 30f, 11f, 6f, 2f, 2f),
    )

    @Test
    fun everyColumnAddsUpToAHundred() {
        assertEquals(TrafficArea.entries.toSet(), wanted.keys)
        for (area in TrafficArea.entries) {
            val mix = area.mix
            assertEquals("$area", 100f, mix.shares.map { it.second }.sum(), 0f)
            assertEquals("$area: each kind once", mix.shares.size, mix.shares.map { it.first }.toSet().size)
            assertEquals("$area", wanted[area], groups.map { kinds -> kinds.map(mix::percent).sum() })
            for (scooters in listOf(false, true)) for (beside in listOf(0f, Map3DStreetLifeEngine.BESIDE_EXTRA)) {
                assertTrue("$area: never more than the places kept clear of one", mix.busDraw(scooters, beside) <= Map3DStreetLifeEngine.BUS_SHARE)
            }
        }
        fun light(area: TrafficArea) = listOf(TrafficKind.KEI_WAGON, TrafficKind.KEI_TRUCK, TrafficKind.MINIBUS).map(area.mix::percent)
        assertEquals(listOf(15f, 10f, 0f), light(TrafficArea.KANSAI))
        assertEquals(listOf(22f, 12f, 0f), light(TrafficArea.KYUSHU))
        assertEquals(listOf(0f, 0f, 1.5f), light(TrafficArea.HONG_KONG))
    }

    @Test
    fun eachMapIsItsPlace() {
        fun of(region: StreetRegion, isTaipei: Boolean = false, longitude: Double = 0.0, isSummer: Boolean = false) =
            TrafficArea.of(region, isTaipei, (longitude * 10_000_000).toLong(), isSummer)
        assertEquals(TrafficArea.TAIPEI, of(StreetRegion.TAIWAN, isTaipei = true))
        assertEquals(TrafficArea.TAIWAN, of(StreetRegion.TAIWAN))
        assertEquals("Osaka", TrafficArea.KANSAI, of(StreetRegion.JAPAN, longitude = 135.5))
        assertEquals("on the line", TrafficArea.KANSAI, of(StreetRegion.JAPAN, longitude = 133.75))
        assertEquals("Hakata", TrafficArea.KYUSHU, of(StreetRegion.JAPAN, longitude = 130.42))
        assertEquals(TrafficArea.HONG_KONG, of(StreetRegion.HONG_KONG, isSummer = true))
        assertEquals(TrafficArea.FINLAND, of(StreetRegion.FINLAND))
        assertEquals(TrafficArea.FINLAND_SUMMER, of(StreetRegion.FINLAND, isSummer = true))
        assertEquals(listOf(5, 6, 7, 8, 9), (1..12).filter(TrafficArea::isFinnishSummer))
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue("the map asks for its own", "roads.lanes(landmarkBoxes, streetArea)" in map && "presetRegion?.anchorLongitudeE7 ?: 0L, streetSummer)" in map)
    }

    /** Of the vehicles of 32,000 places on long main streets, those beside another too, how many in a hundred are of each kind. */
    private fun shares(area: TrafficArea, scooters: Boolean = true, buses: Boolean = true): Map<TrafficKind, Double> {
        val counts = HashMap<TrafficKind, Int>()
        var places = 0
        for (seed in 0 until 400) {
            val lane = lane(area, seed, scooters = scooters, buses = buses)
            val (count, spacing) = checkNotNull(Map3DStreetLifeEngine.places(lane, Map3DTrafficDensity.NORMAL))
            for (index in 0 until count) {
                val vehicle = Map3DStreetLifeEngine.vehicle(index, count, lane, 1f, spacing)
                counts.merge(vehicle.kind, 1, Int::plus)
                if (vehicle.beside != null) counts.merge(TrafficKind.SCOOTER, 1, Int::plus)
                places += 1
            }
        }
        assertEquals(32_000, places)
        val all = counts.values.sum()
        return counts.mapValues { it.value * 100.0 / all }
    }

    @Test
    fun overThirtyTwoThousandPlacesEachShareIsWithinHalfAPointOfTheTable() {
        for (area in TrafficArea.entries) {
            val shares = shares(area)
            println("MEASURE $area " + area.mix.shares.joinToString { (kind, percent) -> "%s %.1f→%.2f".format(kind.swiftName, percent, shares[kind] ?: 0.0) })
            for (kind in TrafficKind.entries) assertEquals("$area $kind", area.mix.percent(kind).toDouble(), shares[kind] ?: 0.0, 0.4999)
            for ((kinds, percent) in groups.zip(wanted.getValue(area))) {
                assertEquals("$area $kinds", percent.toDouble(), kinds.sumOf { shares[it] ?: 0.0 }, 0.4999)
            }
        }
    }

    @Test
    fun whereNoBusOrMotorcycleGoesTheRestKeepTheirProportions() {
        for (area in TrafficArea.entries) for ((scooters, buses) in listOf(false to true, true to false, false to false)) {
            val shares = shares(area, scooters, buses)
            val gone = listOfNotNull(TrafficKind.SCOOTER.takeUnless { scooters }, TrafficKind.BUS.takeUnless { buses })
            val rest = 100.0 - gone.sumOf { area.mix.percent(it).toDouble() }
            for (kind in TrafficKind.entries - gone.toSet()) {
                assertEquals("$area $kind without $gone", area.mix.percent(kind) / rest * 100, shares[kind] ?: 0.0, 1.0)
            }
            for (kind in gone) assertNull("$area $kind", shares[kind])
        }
    }

    private fun places(area: TrafficArea, seeds: Int = 200, half: Float = 5.5f, spacing: Float = 25f) =
        (0 until seeds).asSequence().flatMap { seed ->
            val lane = lane(area, seed, half)
            (0 until 80).asSequence().map { Map3DStreetLifeEngine.vehicle(it, 80, lane, 1f, spacing) }
        }

    @Test
    fun eachPlaceHasItsOwnTaxisLorriesAndBuses() {
        for (area in TrafficArea.entries) {
            val drawn = places(area).groupBy({ it.kind }, { it.special }).mapValues { it.value.toSet() }
            val taxi = when (area.region) {
                StreetRegion.JAPAN -> SpecialKind.JAPAN_TAXI
                StreetRegion.FINLAND -> SpecialKind.FINLAND_TAXI
                else -> null
            }
            assertEquals("$area", setOf(taxi), drawn[TrafficKind.TAXI])
            val lorries = drawn.getValue(TrafficKind.HEAVY_TRUCK)
            assertTrue("$area", area.heavyTruck in lorries)
            val others = setOf(SpecialKind.BOX_TRUCK, SpecialKind.SEMI_FLATBED, SpecialKind.DUMP_TRUCK, SpecialKind.TOW_TRUCK, SpecialKind.FIRE_TRUCK)
            assertTrue("$area $lorries", (others + area.heavyTruck).containsAll(lorries))
            assertTrue("$area", setOf(null, SpecialKind.LOGISTICS_VAN, SpecialKind.AMBULANCE).containsAll(drawn.getValue(TrafficKind.VAN)))
            for ((kind, special) in drawn) if (kind !in listOf(TrafficKind.TAXI, TrafficKind.HEAVY_TRUCK, TrafficKind.VAN)) assertEquals("$area $kind", setOf(null), special)
            val buses = places(area).filter { it.kind == TrafficKind.BUS }.toList()
            val doubleDeckers = buses.count { it.model == StreetModel.DOUBLE_DECKER } / buses.size.toFloat()
            assertEquals("$area", if (area == TrafficArea.HONG_KONG) 0.85f else 0f, doubleDeckers, 0.05f)
        }
    }

    @Test
    fun noLorryGoesDownALaneFiveMetresWide_norWhereTheVehiclesAreClose() {
        for (area in TrafficArea.entries) {
            for ((half, spacing) in listOf(2.5f to 25f, 3.49f to 25f, 5.5f to 12f)) {
                assertTrue("$area $half $spacing", places(area, 100, half, spacing).none { it.kind == TrafficKind.HEAVY_TRUCK })
            }
            assertTrue("$area", places(area, 100, half = 3.5f).any { it.kind == TrafficKind.HEAVY_TRUCK })
            // A van has the lorry's place, so those two together are as many as on a wide road.
            fun goods(half: Float) = places(area, 400, half).count { it.kind == TrafficKind.HEAVY_TRUCK || it.kind == TrafficKind.VAN }
            assertEquals("$area", goods(5.5f), goods(2.5f))
        }
    }

    @Test
    fun noBusIsRightBehindAnother() {
        for (area in TrafficArea.entries) for (seed in 0 until 200) {
            val lane = lane(area, seed)
            val buses = (0 until 80).filter { Map3DStreetLifeEngine.vehicle(it, 80, lane, 1f, 25f).kind == TrafficKind.BUS }.toSet()
            assertTrue("$area $seed", buses.none { (it + 1) % 80 in buses })
        }
    }

    @Test
    fun howeverDense_noneRunsIntoWhatIsBeforeIt() {
        for (area in TrafficArea.entries) for (density in Map3DTrafficDensity.entries) {
            for ((perHundred, half) in listOf(4f to 5.5f, 3f to 6.5f, 2.4f to 3.5f)) for (seed in 0 until 40) {
                val lane = lane(area, seed, half, perHundred, buses = half > 4)
                val places = Map3DStreetLifeEngine.places(lane, density)
                assertEquals(density == Map3DTrafficDensity.NONE, places == null)
                val (count, spacing) = places ?: continue
                val vehicles = List(count) { Map3DStreetLifeEngine.vehicle(it, count, lane, 1f, spacing) }
                for ((index, a) in vehicles.withIndex()) {
                    val b = vehicles[(index + 1) % count]
                    assertTrue("$area $density ${a.kind} ${b.kind} at $spacing m", spacing * (1 + 0.4f * (b.jitter - a.jitter)) > a.half + b.half)
                }
            }
        }
    }

    @Test
    fun queuedAtARedLightALorryKeepsItsOwnLength() {
        val lane = lane(TrafficArea.FINLAND, seed = 3, stops = listOf(Stop(1_000f, 1f, SignalRoad.MAIN, 0)))
        val schedule = checkNotNull(Streets(listOf(lane), Map3DTrafficDensity.NORMAL).schedule(0, 1f))
        val (_, spacing) = checkNotNull(Map3DStreetLifeEngine.places(lane, Map3DTrafficDensity.NORMAL))
        val vehicles = List(schedule.count) { Map3DStreetLifeEngine.vehicle(it, schedule.count, lane, 1f, spacing) }
        assertTrue(vehicles.any { it.kind == TrafficKind.HEAVY_TRUCK })
        assertEquals("no scooters in Finland's winter", vehicles.map { it.half.toDouble() }, schedule.riders.map { it.half })
        val spot = Map3DStreetStopsEngine.Place()
        for (second in 0..600 step 7) {
            val on = vehicles.indices.mapNotNull { rider ->
                if (!schedule.place(rider, second.toDouble(), spot)) return@mapNotNull null
                spot.along to vehicles[rider].half
            }.sortedBy { it.first }
            for ((a, b) in on.zipWithNext()) assertTrue("at $second s", b.first - a.first > a.second + b.second)
        }
    }
}

package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.Bounds
import io.github.a91453.railwaygame.Map3DRealGroundEngine.GroundHooks
import io.github.a91453.railwaygame.Map3DRealGroundEngine.NatureTreeSpecies
import io.github.a91453.railwaygame.Map3DRealGroundEngine.Point2D
import io.github.a91453.railwaygame.Map3DRealGroundEngine.PropInstance
import io.github.a91453.railwaygame.Map3DRealGroundEngine.Road
import io.github.a91453.railwaygame.Map3DRealGroundEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2429: [Map3DBiomeTreesEngine] against `Map3DBiomeTrees.swift`: the Swift source's SHA-256, the golden
 * table `Map3DBiomeTreesTests` makes from the same seed, the rules on the five maps, and an avenue's one species.
 */
class Map3DBiomeTreesEngineTest {
    private val regions = listOf(StreetRegion.TAIWAN, StreetRegion.HONG_KONG, StreetRegion.FINLAND, StreetRegion.JAPAN)
    private val draws = List(1_000) { it.toFloat() / 1_000f }

    private fun street(region: StreetRegion, latitude: Double, elevation: Float): Map<NatureTreeSpecies?, Int> =
        draws.groupingBy { Map3DBiomeTreesEngine.streetSpecies(region, latitude, elevation, snow = false, random = it) }.eachCount()

    private fun forest(region: StreetRegion, latitude: Double, elevation: Float): Map<NatureTreeSpecies?, Int> =
        draws.groupingBy { Map3DBiomeTreesEngine.forestBroadleafSpecies(region, latitude, elevation, snow = false, random = it) }.eachCount()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    @Test
    fun swiftSourceIsTheOnePorted() {
        val source = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DBiomeTrees.swift").readText()
        val bare = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        assertEquals("raw SHA-256 changed: update the Kotlin port first", "fdb4f13323735528d7f8e90dc328e05c7cc888bb5e29bccef413dd2aa74f153f", sha256(source))
        assertEquals("bare SHA-256 changed: update the Kotlin port first", "3496cc4c67280657e681356d35065d8ef4848f63ddb513fed89b64d681a672d0", sha256(bare))
    }

    // region The golden table

    /** Vigna's splitmix64, as the Swift test's. */
    private class SplitMix(var state: ULong) {
        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun double(low: Double, high: Double): Double = low + (high - low) * ((next() shr 11).toDouble() / 9_007_199_254_740_992.0)
    }

    private fun hex(x: Double): String = if (x.isNaN()) "nan" else x.toRawBits().toULong().toString(16)
    private fun hex(x: Float): String = if (x.isNaN()) "nan" else x.toRawBits().toUInt().toString(16)
    private fun name(species: NatureTreeSpecies?): String = if (species == null) "nil" else "prop-tree-" + species.name.lowercase()

    private fun goldenLines(): List<String> {
        val engine = Map3DBiomeTreesEngine
        val rng = SplitMix(2_429uL)
        val lines = ArrayList<String>()
        for ((name, region) in listOf("taiwan", "hongKong", "finland", "japan").zip(regions)) {
            lines += "D|$name|${hex(engine.defaultLatitude(region))}"
            for (index in 0 until 500) {
                val latitude = rng.double(if (index % 5 == 0) -70.0 else 20.0, if (index % 3 == 0) 70.0 else 37.0)
                val elevation = rng.double(-50.0, if (index % 2 == 0) 500.0 else 4_200.0).toFloat()
                val random = rng.double(0.0, 1.0).toFloat()
                lines += listOf(
                    "R", name, index.toString(), hex(engine.effectiveLatitude(latitude, elevation)),
                    hex(engine.timberlineStart(latitude)), hex(engine.timberlineDensity(latitude, elevation)),
                    hex(engine.timberlineScale(latitude, elevation)), hex(engine.coniferShare(latitude, elevation)),
                    name(engine.forestBroadleafSpecies(region, latitude, elevation, snow = false, random = random)),
                    name(engine.streetSpecies(region, latitude, elevation, snow = false, random = random)),
                ).joinToString("|")
            }
        }
        val names = listOf(null, "", "Koskikatu", "Ounasjoentie", "Jätkänkynttilä", "御堂筋", "中山北路二段")
        for (index in 0 until 1_000) {
            val x = rng.double(-300_000.0, 300_000.0)
            val z = rng.double(-300_000.0, 300_000.0)
            var ax = rng.double(-1.0, 1.0)
            var az = rng.double(-1.0, 1.0)
            if (index % 10 == 0) ax = 0.0
            if (index % 15 == 0) az = 0.0
            val length = StrictMath.sqrt(ax * ax + az * az)
            if (length > 0.0) {
                ax /= length
                az /= length
            }
            val random = engine.streetAvenueRandom(x, z, ax, az, 3 + index % 3, names[index % names.size])
            lines += "A|$index|${engine.bearingBucket(ax, az)}|${hex(random)}"
        }
        val odd = listOf(Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, 1e300, -1e300, -0.0, 47.999, 48.0, -48.0, 320.0, -320.0)
        for ((index, x) in odd.withIndex()) {
            lines += "E|$index|" + names.joinToString(",") { hex(engine.streetAvenueRandom(x, x, 0.0, -1.0, 5, it)) }
        }
        return lines
    }

    @Test
    fun goldenTableIsSwiftsToo() {
        val lines = goldenLines()
        assertEquals(3_015, lines.size)
        assertEquals("e105d5652b6194c9", Map3DBiomeTreesEngine.hash(lines.joinToString("\n")).toString(16))
    }

    // endregion

    // region The rules on the five maps

    @Test
    fun conifersAndTheTimberlineFollowLatitudeAndElevation() {
        val engine = Map3DBiomeTreesEngine
        assertEquals(3_200f, engine.timberlineStart(24.0), 0f)
        assertEquals(2_536.6f, engine.timberlineStart(34.7), 0.01f)
        assertEquals(565f, engine.timberlineStart(66.5), 0.01f)
        assertEquals(420f, engine.timberlineStart(90.0), 0f)
        assertEquals(1f, engine.timberlineDensity(24.0, 3_200f), 0f)
        assertEquals(0.15f, engine.timberlineDensity(24.0, 9_000f), 1e-5f)
        assertEquals(1f, engine.timberlineScale(24.0, 3_000f), 0f)
        assertEquals(0.62f, engine.timberlineScale(24.0, 9_000f), 1e-5f)
        assertEquals(0.05f, engine.coniferShare(22.3, 0f), 0f)
        assertEquals(0.78f, engine.coniferShare(24.0, 2_610f), 1e-6f)
        for (elevation in listOf(0f, 80f, 200f)) assertEquals(0.82f, engine.coniferShare(66.5, elevation), 0f)
    }

    @Test
    fun palmsStandOnlyInWarmLowlands() {
        assertEquals(setOf(null, NatureTreeSpecies.BROADLEAF, NatureTreeSpecies.PALM), street(StreetRegion.HONG_KONG, 22.3, 10f).keys)
        assertEquals(setOf(null, NatureTreeSpecies.BROADLEAF, NatureTreeSpecies.CYPRESS), street(StreetRegion.HONG_KONG, 22.3, 250f).keys)
        val taipei = street(StreetRegion.TAIWAN, 25.05, 10f)
        val kaohsiung = street(StreetRegion.TAIWAN, 22.64, 10f)
        for (city in listOf(taipei, kaohsiung)) assertTrue(city.getValue(null) in 400..480)
        assertTrue(kaohsiung.getValue(NatureTreeSpecies.PALM) > taipei.getValue(NatureTreeSpecies.PALM))
        assertNull(street(StreetRegion.TAIWAN, 23.5, 350f)[NatureTreeSpecies.PALM])
        assertTrue(street(StreetRegion.JAPAN, 31.6, 5f).containsKey(NatureTreeSpecies.PALM))
        for ((latitude, elevation) in listOf(33.59 to 5f, 34.7 to 5f, 35.0 to 50f, 32.5 to 5f, 31.6 to 100f)) {
            assertNull("$latitude $elevation", street(StreetRegion.JAPAN, latitude, elevation)[NatureTreeSpecies.PALM])
        }
        assertTrue(forest(StreetRegion.TAIWAN, 24.0, 50f).getValue(NatureTreeSpecies.PALM) in 60..100)
        for (region in regions) {
            for (elevation in 300..4_000 step 50) {
                val found = forest(region, Map3DBiomeTreesEngine.defaultLatitude(region), elevation.toFloat())
                assertNull(found[NatureTreeSpecies.PALM])
                if (elevation >= 900) {
                    assertNull(found[NatureTreeSpecies.SAKURA])
                    assertNull(found[NatureTreeSpecies.ICHO])
                }
            }
            for (random in draws) {
                assertNull(Map3DBiomeTreesEngine.streetSpecies(region, 66.5, 90f, snow = true, random = random))
                assertNull(Map3DBiomeTreesEngine.forestBroadleafSpecies(region, 66.5, 90f, snow = true, random = random))
            }
        }
    }

    // endregion

    // region One species an avenue

    private val models: Map<NatureTreeSpecies, Int> = NatureTreeSpecies.entries.associateWith { 100 + it.ordinal }

    private fun trees(roads: List<Road>, streets: StreetRegion, ground: Float = 0f, latitude: Double? = null): List<PropInstance> {
        val builder = Map3DRealGroundEngine.Builder(
            originX = 1_000_000.0,
            originY = 2_000_000.0,
            streets = streets,
            hooks = object : GroundHooks {
                override val natureTreeModels = models
                override fun drawnGround(x: Float, z: Float): Float = ground
                override fun latitudeAtZ(z: Float): Double? = latitude
            },
        )
        builder.addStreetProps(roads)
        return builder.props.values.flatten().filter { it.model == 1 || it.model >= 100 }
    }

    private fun road(oneway: Boolean, vararg points: Point2D): Road =
        Road(RoadKind.PRIMARY, isRamp = false, points.toList(), Bounds(-5_000.0, -5_000.0, 5_000.0, 5_000.0), oneway = oneway)

    @Test
    fun anAvenuesTwoSidesAndCarriagewaysMatch() {
        val seen = HashSet<Int>()
        for (streets in listOf(StreetRegion.TAIWAN, StreetRegion.HONG_KONG)) {
            // Which side the other carriageway is on.
            val side = streets.trafficSide.toDouble()
            for (step in 0 until 8) {
                val offset = step * 6.0
                val eastward = offset + 11.0 * side
                val westward = offset - 11.0 * side
                for (roads in listOf(
                    listOf(road(false, Point2D(-1_000.0, offset), Point2D(1_000.0, offset))),
                    listOf(
                        road(true, Point2D(-1_000.0, eastward), Point2D(1_000.0, eastward)),
                        road(true, Point2D(1_000.0, westward), Point2D(-1_000.0, westward)),
                    ),
                )) {
                    val trees = trees(roads, streets)
                    assertTrue(trees.size > 200)
                    val stretches = trees.groupBy { StrictMath.floor((it.transform[12].toDouble() + 1_000_000.0 / 64.0) / 320.0) }
                    for ((stretch, row) in stretches) {
                        assertEquals("$streets, ${roads.size} roads at $offset m, stretch $stretch", 1, row.map { it.model }.toSet().size)
                        seen += row[0].model
                        if (row.size > 10) assertTrue("their sizes still differ", row.map { it.transform[9] }.toSet().size > 5)
                    }
                }
            }
        }
        assertTrue("different ones on different stretches", seen.size > 3)
    }

    /** The builder asks where the tree stands: its latitude and the ground there. */
    @Test
    fun theBuilderPlantsByLatitudeAndElevation() {
        val roads = List(40) { road(false, Point2D(-1_500.0, it * 100.0 - 2_000.0), Point2D(1_500.0, it * 100.0 - 2_000.0)) }
        val palm = models.getValue(NatureTreeSpecies.PALM)
        fun palms(region: StreetRegion, ground: Float, latitude: Double?) = trees(roads, region, ground, latitude).count { it.model == palm }
        assertTrue(palms(StreetRegion.TAIWAN, 10f, 25.05) > 0)
        assertTrue("a blank map has its region's latitude", palms(StreetRegion.TAIWAN, 10f, null) > 0)
        assertEquals(0, palms(StreetRegion.TAIWAN, 400f, 25.05))
        assertEquals(0, palms(StreetRegion.HONG_KONG, 260f, 22.3))
        assertTrue(palms(StreetRegion.JAPAN, 5f, 31.6) > 0)
        assertEquals(0, palms(StreetRegion.JAPAN, 5f, 35.0))
        assertFalse(trees(roads, StreetRegion.FINLAND, 90f, 66.5).any { it.model == palm })
    }

    // endregion
}

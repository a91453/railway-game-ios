package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.SpecialKind
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.StreetModel
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.Streets
import io.github.a91453.railwaygame.Map3DTrafficMixEngine.TrafficArea
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Decision 2335: from GameCoreC's mesh to the vehicles in the scene, all but
 * Filament: the roads read back, the packed meshes, the clocks, and which
 * models a frame makes, moves and hides.
 */
class StreetTraffic3DTest {
    // region A land to read

    /** A mesh of squares as GameCoreC's: 36 bytes a vertex. */
    class Land {
        private val points = ArrayList<FloatArray>()
        private val surfaces = ArrayList<Int>()

        fun square(vararg corners: FloatArray, surface: Int = 0) {
            points += corners
            repeat(4) { surfaces += surface }
        }

        /** `Scene3DMesh.addBeam`'s top. */
        fun road(ax: Float, az: Float, bx: Float, bz: Float, half: Float, ay: Float = 1f, by: Float = ay) {
            val length = sqrt((bx - ax) * (bx - ax) + (bz - az) * (bz - az))
            val px = -(bz - az) / length * half
            val pz = (bx - ax) / length * half
            square(
                floatArrayOf(ax - px, ay, az - pz), floatArrayOf(ax + px, ay, az + pz),
                floatArrayOf(bx + px, by, bz + pz), floatArrayOf(bx - px, by, bz - pz), surface = 2,
            )
        }

        fun box(minX: Float, minZ: Float, maxX: Float, maxZ: Float, low: Float, high: Float) {
            val corners = listOf(minX to minZ, maxX to minZ, maxX to maxZ, minX to maxZ)
            for (at in 0..3) {
                val (x0, z0) = corners[at]
                val (x1, z1) = corners[(at + 1) % 4]
                square(floatArrayOf(x0, low, z0), floatArrayOf(x1, low, z1), floatArrayOf(x1, high, z1), floatArrayOf(x0, high, z0))
            }
            square(floatArrayOf(minX, high, minZ), floatArrayOf(minX, high, maxZ), floatArrayOf(maxX, high, maxZ), floatArrayOf(maxX, high, minZ))
        }

        internal fun solid(): StreetRoads3D.Solid {
            val vertices = ByteBuffer.allocateDirect(points.size * 36).order(ByteOrder.nativeOrder())
            for (at in points.indices) {
                points[at].forEach(vertices::putFloat)
                vertices.position(at * 36 + 32)
                vertices.putInt(surfaces[at])
            }
            vertices.flip()
            val indices = ByteBuffer.allocateDirect(points.size * 6).order(ByteOrder.nativeOrder())
            for (at in points.indices step 4) for (corner in intArrayOf(0, 1, 2, 0, 2, 3)) indices.putInt(at + corner)
            indices.flip()
            return StreetRoads3D.Solid(vertices, points.size, indices, points.size / 4 * 6)
        }
    }

    private fun stretches(land: Land, boxes: List<StreetRoads3D.Box> = emptyList(), others: List<StreetRoads3D.Solid> = emptyList()): List<Pair<Int, Int>> =
        StreetRoads3D.of(land.solid(), ground = null) { others }.lanes(boxes, TrafficArea.TAIPEI).map { lane ->
            val from = FloatArray(5).also { lane.path.at(0f, it) }
            val to = FloatArray(5).also { lane.path.at(lane.path.length, it) }
            (if (from[4] == 0f) from[0] else from[2]).toInt() to (if (from[4] == 0f) to[0] else to[2]).toInt()
        }

    @Test
    fun aLandWithNoRoadsHasNoLanes() {
        val land = Land().apply { box(0f, 0f, 20f, 20f, 0f, 30f) }
        val roads = StreetRoads3D.of(land.solid(), ground = null)
        assertTrue(roads.isEmpty)
        assertEquals(0, roads.lanes(emptyList(), TrafficArea.TAIWAN).size)
    }

    @Test
    fun aRoadIsDrivenButForWhatStandsOnIt() {
        val land = Land().apply { road(0f, 0f, 1_000f, 0f, half = 16f) }
        assertEquals(listOf(0 to 1_000), stretches(land))
        // Beside the road, over it as a bridge, and a kerb: none in the way.
        land.box(100f, 17f, 140f, 60f, 0f, 30f)
        land.box(200f, -30f, 212f, 30f, 7f, 8f)
        land.box(300f, -30f, 310f, 30f, 0f, 1.4f)
        assertEquals(listOf(0 to 1_000), stretches(land))
        // A house on one side of it: the whole road stops there, three metres short.
        land.box(400f, 5f, 440f, 60f, 0f, 30f)
        assertEquals(listOf(0 to 397, 443 to 1_000), stretches(land))
        // A hall longer than the shortest stretch: no one drives indoors.
        val hall = Land().apply { box(600f, -60f, 760f, 60f, 0f, 40f) }.solid()
        assertEquals(listOf(0 to 397, 443 to 597, 763 to 1_000), stretches(land, others = listOf(hall)))
    }

    @Test
    fun aLandmarkKnownByItsBoxStandsInTheWay_onlyOverAWholeSide() {
        val land = Land().apply { road(0f, 0f, 1_000f, 0f, half = 16f) }
        assertEquals(listOf(0 to 297, 353 to 1_000), stretches(land, listOf(StreetRoads3D.Box(300f, 0f, -40f, 350f, 30f, 40f))))
        assertEquals("its corner alone", listOf(0 to 1_000), stretches(land, listOf(StreetRoads3D.Box(300f, 0f, 9f, 350f, 30f, 40f))))
        assertEquals("far over it", listOf(0 to 1_000), stretches(land, listOf(StreetRoads3D.Box(300f, 12f, -40f, 350f, 30f, 40f))))
    }

    @Test
    fun aRoadUnderTheGroundHasNoTraffic() {
        val cells = TerrainHeights3D.HALF_CELLS * 2
        val step = TerrainHeights3D.CELL_METRES
        val land = Land()
        // Flat at 0, but a ridge 9 m high along x = 1,200.
        fun height(x: Float) = if (abs(x - 1_200f) < 1f) 9f else 0f
        for (row in 0 until cells) for (column in 0 until cells) {
            val x = (column - cells / 2) * step
            val z = (row - cells / 2) * step
            land.square(
                floatArrayOf(x, height(x), z), floatArrayOf(x, height(x), z + step),
                floatArrayOf(x + step, height(x + step), z + step), floatArrayOf(x + step, height(x + step), z),
            )
        }
        land.road(0f, 30f, 2_400f, 30f, half = 16f, ay = 0.28f)
        val solid = land.solid()
        val ground = checkNotNull(TerrainHeights3D.of(solid.vertices, solid.vertexCount))
        val lanes = StreetRoads3D.of(solid, ground).lanes(emptyList(), TrafficArea.TAIWAN)
        assertEquals(2, lanes.size)
        for (lane in lanes) {
            val at = FloatArray(5)
            for (metre in 0..lane.path.length.toInt()) {
                lane.path.at(metre.toFloat(), at)
                assertTrue("${at[0]}", ground.heightAt(at[0].toDouble(), 30.0) < at[1])
            }
        }
    }

    @Test
    fun roadsThatCrossOnTheLevelHaveSignals_thoseOverEachOtherNone() {
        val land = Land().apply {
            road(0f, 0f, 1_000f, 0f, half = 18f)
            road(500f, -400f, 500f, 400f, half = 16f)
        }
        val (wide, narrow) = StreetRoads3D.of(land.solid(), ground = null).lanes(emptyList(), TrafficArea.TAIPEI)
        assertEquals(listOf(471.2f to 1f, 528.8f to -1f), wide.stops.map { it.at to it.direction })
        assertEquals(listOf(369.2f to 1f, 430.8f to -1f), narrow.stops.map { it.at to it.direction })
        assertTrue(wide.stops.all { it.road == Map3DStreetStopsEngine.SignalRoad.MAIN } && narrow.stops.all { it.road == Map3DStreetStopsEngine.SignalRoad.CROSS })
        assertEquals("one junction, one clock", 1, (wide.stops + narrow.stops).map { it.group }.toSet().size)
        assertEquals(listOf(18f, 16f), listOf(wide.half, narrow.half))
        assertTrue(wide.twoWay && wide.buses && wide.scooters && wide.area == TrafficArea.TAIPEI)

        val over = Land().apply {
            road(0f, 0f, 1_000f, 0f, half = 18f)
            road(500f, -400f, 500f, 400f, half = 16f, ay = 8f)
        }
        assertTrue(StreetRoads3D.of(over.solid(), ground = null).lanes(emptyList(), TrafficArea.TAIPEI).all { it.stops.isEmpty() })
    }

    /** Decision 2351: read back from the mesh at a slant, two roads of one width differ in the last digits. */
    @Test
    fun ofTwoRoadsAsWideTheFirstIsTheMainOne_atAnySlant() {
        for (degrees in 0 until 360 step 7) {
            fun Land.crossing(turn: Int) {
                val x = (cos(Math.toRadians((degrees + turn).toDouble())) * 400).toFloat()
                val z = (sin(Math.toRadians((degrees + turn).toDouble())) * 400).toFloat()
                road(-x, -z, x, z, half = 16f)
            }
            val (first, other) = StreetRoads3D.of(Land().apply { crossing(0); crossing(75) }.solid(), ground = null).lanes(emptyList(), TrafficArea.KANSAI)
            assertEquals("$degrees", listOf(Map3DStreetStopsEngine.SignalRoad.MAIN), first.stops.map { it.road }.distinct())
            assertEquals("$degrees", listOf(Map3DStreetStopsEngine.SignalRoad.CROSS), other.stops.map { it.road }.distinct())
        }
    }

    /** Decision 2351: where iOS paints the stop line, from the junction's middle, at any slant and with the region's scooter box or none. */
    @Test
    fun theStopLineIsAsFarOutAsIOSs_atASlantAndInEveryRegion() {
        fun before(degrees: Double, area: TrafficArea): List<Float> {
            val x = (cos(Math.toRadians(degrees)) * 400).toFloat()
            val z = (sin(Math.toRadians(degrees)) * 400).toFloat()
            val land = Land().apply {
                road(0f, 0f, 1_000f, 0f, half = 18f)
                road(500f - x, -z, 500f + x, z, half = 16f)
            }
            return StreetRoads3D.of(land.solid(), ground = null).lanes(emptyList(), area).first().stops.map { (500 - it.at) * it.direction }
        }
        for (area in TrafficArea.entries) {
            // The kerb gap, the crossing, the gap to it, the box and half the line.
            val paint = 3.0 + 3.6 + 2.0 + (if (area.region == StreetRegion.TAIWAN) 4.0 else 0.0) + 0.2
            for ((degrees, clear) in listOf(90.0 to 16.0, 120.0 to 16 / sin(Math.toRadians(60.0)), 50.0 to 16 / sin(Math.toRadians(50.0)), 20.0 to 16 / 0.5)) {
                val told = before(degrees, area)
                assertEquals("$area $degrees", 2, told.size)
                for (metres in told) assertEquals("$area $degrees", clear + paint, metres.toDouble(), 1e-3)
            }
            assertEquals("all but in line: one road", emptyList<Float>(), before(8.0, area))
        }
    }

    /** Decision 2351: one still coming onto the road is behind its start (`along` below 0), and is not drawn, whichever way it goes. */
    @Test
    fun whoIsNotYetOnTheRoadIsNotDrawn() {
        val land = Land().apply {
            road(0f, 0f, 1_000f, 0f, half = 18f)
            road(500f, -400f, 500f, 400f, half = 16f)
        }
        val streets = Streets(StreetRoads3D.of(land.solid(), ground = null).lanes(emptyList(), TrafficArea.TAIPEI).take(1), Map3DTrafficDensity.NORMAL)
        val spot = Map3DStreetStopsEngine.Place()
        val frame = Map3DStreetLifeEngine.Frame()
        var behind = 0
        for (second in 0 until 280) {
            var on = 0
            for (direction in listOf(1f, -1f)) {
                val schedule = checkNotNull(streets.schedule(0, direction))
                for (rider in schedule.riders.indices) {
                    if (!schedule.place(rider, second.toDouble(), spot)) continue
                    if (spot.along > 0 && spot.along < 1_000) on += 1 else behind += 1
                }
            }
            streets.frame(500f, 0f, 1_200f, 0.0, Map3DStreetLimits(0, 10_000, 10_000), second.toDouble(), frame)
            assertEquals("$second", on, frame.count)
            for (at in 0 until frame.count) assertTrue(frame.places[at * 5] in 0f..1_000f && frame.size[at] > 0)
        }
        assertTrue("some were", behind > 0)
    }

    // endregion

    // region The vehicles' meshes

    private val packed: ByteArray by lazy {
        val file = StringsAndWiringTestSources.mainDir().absoluteFile.parentFile!!.parentFile!!.resolve("build/generated/streetVehicles/${StreetVehicleMeshes.ASSET}")
        assertTrue("the build packs it: ${file.path}", file.isFile)
        file.readBytes()
    }
    private val meshes: StreetVehicleMeshes by lazy { checkNotNull(StreetVehicleMeshes.decode(packed)) }

    /** The triangles iOS's own models have (`Map3DStreetModel.model()`, `Map3DStreetVehiclesWaveB1.model(_:far:)`). */
    @Test
    fun everyVehicleHasIOSsMesh() {
        val triangles = mapOf(
            "scooter" to 160, "scooterPair" to 204, "car" to 986, "van" to 1_036, "bus" to 2_212, "lowFloorBus" to 2_212, "coachBus" to 2_884,
            "midiBus" to 2_627, "stepScooter" to 652, "stepScooterPair" to 768, "electricScooter" to 612, "deliveryScooter" to 694,
            "doubleDecker" to 2_488, "minibus" to 2_224, "taxi" to 2_086, "suv" to 1_094, "yellowTaxi" to 1_026, "keiWagon" to 910, "keiTruck" to 872,
            "veh-fire-truck" to 948, "veh-fire-truck-far" to 420, "veh-ambulance" to 816, "veh-ambulance-far" to 404,
            "veh-logistics-van" to 592, "veh-logistics-van-far" to 220, "veh-box-truck" to 716, "veh-box-truck-far" to 332,
            "veh-semi-flatbed" to 1_176, "veh-semi-flatbed-far" to 492, "veh-tow-truck" to 644, "veh-tow-truck-far" to 292,
            "veh-dump-truck" to 684, "veh-dump-truck-far" to 300, "car-sedan-far" to 100, "car-compact-far" to 100,
            // Decision 2343: the regions' own.
            "car-taxi-japan" to 1_046, "car-taxi-japan-far" to 112, "car-taxi-finland" to 1_334, "car-taxi-finland-far" to 112,
            "veh-heavy-truck-taiwan" to 332, "veh-heavy-truck-taiwan-far" to 120, "veh-heavy-truck-japan" to 300, "veh-heavy-truck-japan-far" to 112,
            "veh-heavy-truck-hong-kong" to 344, "veh-heavy-truck-hong-kong-far" to 144, "veh-heavy-truck-finland" to 420, "veh-heavy-truck-finland-far" to 160,
        )
        assertEquals(triangles, StreetVehicleMeshes.NAMES.withIndex().associate { (index, name) -> name to meshes.triangles(index) })
        for (index in StreetVehicleMeshes.NAMES.indices) {
            val name = StreetVehicleMeshes.NAMES[index]
            val mesh = meshes.mesh(index, 0x112233)
            assertEquals(name, 0f, mesh.minY, 0.002f)
            assertTrue("$name is longer than wide, its middle at the origin", mesh.maxX - mesh.minX > mesh.maxZ - mesh.minZ && abs(mesh.maxX + mesh.minX) < 0.4f)
            assertEquals(name, mesh.vertexCount * 36, mesh.vertices.remaining())
            assertEquals(name, mesh.vertexCount, mesh.indexCount)
        }
        for (model in StreetModel.entries.filterNot { it.isScooter }) {
            assertEquals(model.name, model.half, meshes.mesh(Map3DStreetLifeEngine.mesh(model), 0).maxX, 0.12f)
        }
        for (kind in SpecialKind.entries) for (far in listOf(false, true)) {
            val mesh = meshes.mesh(Map3DStreetLifeEngine.mesh(kind, far), 0)
            assertEquals(kind.name, kind.length, mesh.maxX - mesh.minX, 0.02f)
        }
    }

    @Test
    fun aVehicleTakesItsPaint_andItsLampsGlow() {
        val car = Map3DStreetLifeEngine.mesh(StreetModel.CAR)
        fun colours(mesh: PackedMesh3D, surface: Int) = (0 until mesh.vertexCount)
            .filter { mesh.vertices.get(it * 36 + 32).toInt() == surface }.map { mesh.vertices.getInt(it * 36 + 20) }.toSet()
        val red = 0xFF3F47D9.toInt()
        val painted = meshes.mesh(car, red)
        assertTrue(red in colours(painted, 0))
        assertEquals("the head and tail lamps", 2, colours(painted, 4).size)
        assertTrue("nothing is seen through", (colours(painted, 0) + colours(painted, 4)).all { it ushr 24 == 0xFF })
        assertEquals(red, meshes.paintOf(car, red))
        assertEquals("a fire engine is its own red", 0, meshes.paintOf(Map3DStreetLifeEngine.mesh(SpecialKind.FIRE_TRUCK, far = false), red))
    }

    @Test
    fun aBrokenFileGivesNoMeshes() {
        assertNull(StreetVehicleMeshes.decode(ByteArray(0)))
        assertNull(StreetVehicleMeshes.decode(packed.copyOf(packed.size - 1)))
        assertNull(StreetVehicleMeshes.decode(packed.copyOf(1_000)))
        assertNotNull(StreetVehicleMeshes.decode(packed))
    }

    // endregion

    // region The clocks

    @Test
    fun theClockGoesByTheSignalsUpToTenTimes_andStandsStillPaused() {
        val clock = StreetClock()
        var now = 5_000.0
        fun run(speed: Int, seconds: Double) {
            var last = clock.signals
            repeat((seconds * 60).toInt()) {
                now += speed / 60.0
                clock.step(now.toLong(), speed, 1f / 60)
                val signals = clock.signals
                if (signals != null && last != null) assertTrue("never back", signals >= last!!)
                if (signals != null) assertEquals(now, signals, 1.6)
                last = signals
            }
        }
        run(1, 10.0)
        assertNotNull(clock.signals)
        run(10, 10.0)
        assertNotNull(clock.signals)
        val held = clock.signals
        val seconds = clock.seconds
        repeat(60) { clock.step(now.toLong(), 0, 1f / 60) }
        assertEquals("paused, by the signals", held!!, clock.signals!!, 1e-9)
        assertEquals(seconds, clock.seconds, 0.0)
        run(60, 5.0)
        assertNull("faster, they no longer change", clock.signals)
        assertEquals("by the seconds on the screen", seconds + 5, clock.seconds, 0.05)
        repeat(60) { clock.step(now.toLong(), 0, 1f / 60) }
        assertNull("paused, as the last speed left them", clock.signals)
        // Another save: at once at its own time.
        clock.step(90_000, 1, 1f / 60)
        assertEquals(90_000.0, clock.signals!!, 1.0)
    }

    // endregion

    // region The models in the scene

    private class Stage : StreetTraffic3D.Stage<String, Int> {
        val uploads = ArrayList<String>()
        val places = HashMap<Int, FloatArray>()
        val hidden = HashSet<Int>()
        val dropped = ArrayList<Int>()
        var stood = 0

        override fun upload(mesh: PackedMesh3D, castsShadow: Boolean): String = mesh.name.also(uploads::add)
        override fun stand(model: String): Int = stood++
        override fun place(entity: Int, matrix: FloatArray) {
            places[entity] = matrix.copyOf()
            hidden -= entity
        }
        override fun hide(entity: Int) {
            hidden += entity
        }
        override fun drop(model: String, entities: List<Int>) {
            dropped += entities
        }
        val shown: Int get() = places.keys.count { it !in hidden && it !in dropped }
    }

    private val world = WorldFrame(40_000, 40_000.0, FloatArray(0), 1, 0, DoubleArray(0), 0, FloatArray(0), 0, 0)

    private fun traffic(stage: Stage, density: Map3DTrafficDensity = Map3DTrafficDensity.NORMAL, area: TrafficArea = TrafficArea.TAIPEI): StreetTraffic3D<String, Int> {
        val land = Land().apply { for (row in 0 until 6) road(-1_500f, row * 80f, 1_500f, row * 80f, half = 16f) }
        val roads = StreetRoads3D.of(land.solid(), ground = null)
        return StreetTraffic3D(stage).apply {
            this.density = density
            load(meshes)
            drive(Streets(roads.lanes(emptyList(), area), density))
        }
    }

    private fun StreetTraffic3D<String, Int>.steps(count: Int, distance: Float = 400f, budget: Map3DMotionBudget = Map3DMotionBudget(Map3DDeviceTier.STANDARD)) =
        repeat(count) { step(world, 1f / 60, still = false, x = 0f, z = 200f, distance = distance, budget = budget) }

    @Test
    fun modelsAreMadeAFewAFrame_thenOnlyMoved() {
        val stage = Stage()
        val traffic = traffic(stage)
        traffic.steps(1)
        assertTrue("${stage.uploads.size}", stage.uploads.size in 1..StreetTraffic3D.MOST_UPLOADS)
        traffic.steps(120)
        val made = stage.uploads.size
        val limits = Map3DMotionBudget(Map3DDeviceTier.STANDARD).limits()
        assertTrue("${traffic.vehicles}", traffic.vehicles in limits.vehicles * 9 / 10..limits.vehicles)
        assertEquals(traffic.vehicles, stage.shown)
        assertTrue(traffic.triangles in 20_000..Map3DDeviceTier.STANDARD.triangles)
        traffic.steps(120)
        assertTrue("those seen are not made again: $made ${stage.uploads.size}", stage.uploads.size <= made + 6)
        assertEquals(stage.uploads.size, traffic.modelCount)
        // Each is a turn and a size: as long ahead as up, on the road.
        for ((entity, matrix) in stage.places) if (entity !in stage.hidden) {
            assertEquals(matrix[5], sqrt(matrix[0] * matrix[0] + matrix[2] * matrix[2]), 1e-3f)
            assertEquals(1.02f, matrix[13], 1e-3f)
            assertEquals(1f, matrix[15])
        }
    }

    /** Decision 2343: however the place's vehicles are mixed, within the uploads, the vehicles and the triangles there were. */
    @Test
    fun everyAreasTrafficKeepsWithinTheFramesLimits() {
        for (area in TrafficArea.entries) for (tier in Map3DDeviceTier.entries) {
            val budget = Map3DMotionBudget(tier)
            val limits = budget.limits(trafficDensity = Map3DTrafficDensity.BUSY)
            val stage = Stage()
            val traffic = traffic(stage, Map3DTrafficDensity.BUSY, area)
            var made = 0
            repeat(160) {
                traffic.steps(1, budget = budget)
                assertTrue("$area $tier", stage.uploads.size - made <= StreetTraffic3D.MOST_UPLOADS)
                made = stage.uploads.size
            }
            assertTrue("$area $tier ${traffic.vehicles}", traffic.vehicles <= limits.vehicles)
            assertTrue("$area $tier ${traffic.triangles}", traffic.triangles <= tier.triangles)
            assertEquals(traffic.vehicles, stage.shown)
        }
    }

    @Test
    fun noTrafficAndFarOutHideThemAll_andAnotherDensityShowsAtOnce() {
        val stage = Stage()
        val traffic = traffic(stage)
        traffic.steps(120)
        assertTrue(stage.shown > 0)
        traffic.density = Map3DTrafficDensity.NONE
        traffic.steps(1)
        assertEquals("the very next frame", 0, stage.shown)
        assertEquals(0, traffic.triangles)
        traffic.density = Map3DTrafficDensity.NORMAL
        traffic.steps(1)
        assertTrue("their models are kept", stage.shown > 100)
        traffic.steps(1, distance = 2_000f)
        assertEquals("too far out to see any", 0, stage.shown)
        traffic.steps(1)
        assertTrue(stage.shown > 100)
        traffic.drive(null)
        assertEquals("another land", 0, stage.shown)
        traffic.release()
        assertEquals("nothing is left on the GPU", stage.stood, stage.dropped.toSet().size)
        assertEquals(0, traffic.modelCount)
    }

    @Test
    fun aPhoneInTroubleDrawsFewer() {
        assertEquals(Map3DLoadStep.FULL, StreetTraffic3D.loadStep(isShortOfMemory = false, ThermalLevel.LIGHT, savesPower = false))
        assertEquals(Map3DLoadStep.FEWER_ON_STREETS, StreetTraffic3D.loadStep(isShortOfMemory = false, ThermalLevel.MODERATE, savesPower = true))
        assertEquals(Map3DLoadStep.FEWEST_ON_STREETS, StreetTraffic3D.loadStep(isShortOfMemory = false, ThermalLevel.SEVERE, savesPower = true))
        assertEquals(Map3DLoadStep.FEWEST_ON_STREETS, StreetTraffic3D.loadStep(isShortOfMemory = true, ThermalLevel.NONE, savesPower = false))
        val counts = listOf(Map3DLoadStep.FULL, Map3DLoadStep.FEWER_ON_STREETS, Map3DLoadStep.FEWEST_ON_STREETS).map { step ->
            val stage = Stage()
            traffic(stage).also { it.steps(120, budget = Map3DMotionBudget(Map3DDeviceTier.STANDARD, step)) }.vehicles
        }
        assertEquals(counts.sortedDescending(), counts)
        assertTrue(counts.last() in 1..counts.first() / 3)
    }

    @Test
    fun theMapReadsTheRoadsOffTheMainThread_andGivesTheModelsBack() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue("moveStreetTraffic(frame, sinceLast)" in map)
        val roads = map.substringAfter("streetRoads = if (sceneMesh == null || sceneMesh.roadIndexCount == 0) null else ").substringBefore("\n    }\n")
        assertTrue(roads.startsWith("withContext(Dispatchers.Default) {") && "StreetRoads3D.of(" in roads)
        assertTrue("streetTraffic.release()" in map.substringAfter("fun trimRebuildableCaches() {").substringBefore("\n    }\n"))
        val destroy = map.substringAfter("    fun destroy() {").substringBefore("engine.destroyMaterialInstance(matCity)")
        assertTrue("before the material they are drawn with", "streetTraffic.release()" in destroy)
        val stand = map.substringAfter("private fun makeStreetVehicle(").substringBefore("\n    }\n")
        assertTrue("the vertex colour material there was", ".material(0, matCity)" in stand)
        val gradle = StringsAndWiringTestSources.repositoryFile("Android/app/build.gradle.kts").readText()
        assertTrue(Regex("""dependsOn\([^)]*\bstreetVehicleMeshes\b""").containsMatchIn(gradle))
        assertTrue(File(StringsAndWiringTestSources.repositoryFile("Android/street/pack_street_vehicles.py").path).isFile)
    }

    // endregion
}

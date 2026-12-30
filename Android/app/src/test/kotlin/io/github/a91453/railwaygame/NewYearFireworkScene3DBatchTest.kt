package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.time.LocalDateTime
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2020: the fireworks' sparks as Filament vertices, and each shell's boom with its side, given once. */
class NewYearFireworkScene3DBatchTest {
    private val engine = Map3DNewYearFireworks
    private val taipei = ZoneId.of("Asia/Taipei")
    private val night = FireworkConditions(festiveDecorationsEnabled = true, reduceMotion = false, isNight = true)
    private val batch = NewYearFireworkScene3DBatch()

    private fun at(text: String): Long = LocalDateTime.parse(text).atZone(taipei).toInstant().toEpochMilli()
    /** An hour into the year, when the shows are as on the evening before (decision 2419 has a finale at later itself). */
    private val later = at("2027-01-01T01:00:00")

    private val anchors = mapOf(
        CameraMapRegion.TAIWAN to Triple("taiwan", 250_477_000L, 1_215_170_000L),
        CameraMapRegion.HONG_KONG to Triple("hongKong", 222_850_160L, 1_141_583_660L),
        CameraMapRegion.KANSAI to Triple("kansai", 347_024_960L, 1_354_953_782L),
        CameraMapRegion.KYUSHU to Triple("fukuoka", 335_895_973L, 1_304_203_736L),
        CameraMapRegion.ROVANIEMI to Triple("rovaniemi", 664_980_450L, 257_052_740L),
    )

    private fun frame(map: CameraMapRegion): SceneGeoFrame {
        val (id, latitude, longitude) = anchors.getValue(map)
        return SceneGeoFrame.of(WorldRegionInfo(id, false, true, 640_000, 640_000, latitude, longitude, 0, 0), emptyList())!!
    }

    private val ground = 6.0
    private fun stages(map: CameraMapRegion) = engine.stages(map, frame(map), 0.0) { _, _ -> ground }
    private val tower = stages(CameraMapRegion.TAIWAN).first { it.show == FireworkShow.TAIPEI_101 }
    private val dadaocheng = stages(CameraMapRegion.TAIWAN).first { it.show == FireworkShow.DADAOCHENG }
    private val harbour = stages(CameraMapRegion.HONG_KONG).first { it.show == FireworkShow.VICTORIA_HARBOUR }

    /** From [metres] south of the middle of [stage]'s sky, looking north at it. */
    private fun south(stage: FireworkStage, metres: Double) = with(stage.centre) { SpeedSense3D.Eye(x, y, z + metres, x, y, z) }

    private fun NewYearFireworkScene3DBatch.show(
        now: Long, stages: List<FireworkStage>, camera: SpeedSense3D.Eye,
        conditions: FireworkConditions = night, tier: Map3DRideTier? = null, clock: Double = now / 1_000.0,
    ) = update(now, clock, taipei, conditions, stages, camera, tier)

    private val NewYearFireworkScene3DBatch.heard get() = (0 until cueCount).map { cue(it) }

    /** The first shell of the gala over [stage] that [wanted] takes. */
    private fun shell(stage: FireworkStage, wanted: (FireworkShell) -> Boolean): FireworkShell =
        generateSequence(later / engine.GALA_EVERY) { it + 1 }.take(400)
            .flatMap { engine.salvo(FireworkMode.GALA, stage, it) }.first(wanted)

    /** One with no other in the air until 1.9 s after it goes up: alone for the first 400 ms it is open. */
    private fun lone(stage: FireworkStage, wanted: (FireworkShell) -> Boolean = { true }): FireworkShell =
        shell(stage) { it.index == 0 && engine.beat(it.salvo) == Map3DNewYearFireworks.Beat.OVERTURE && wanted(it) }

    private class Vertex(val place: List<Float>, val tangent: List<Float>, val colour: Int, val uv: List<Float>, val surface: Int)

    /** As Filament reads it (`buildVertexBuffer`): FLOAT3, SHORT4, UBYTE4, FLOAT2, UBYTE4 in 36 bytes. */
    private fun vertices(from: ByteBuffer = batch.vertices): List<Vertex> {
        val buffer = from.duplicate().order(ByteOrder.nativeOrder())
        assertEquals(0, buffer.position())
        assertEquals(0, buffer.limit() % 36)
        return List(buffer.limit() / 36) {
            Vertex(
                List(3) { buffer.getFloat() }, List(4) { maxOf(buffer.getShort() / 32_767f, -1f) }, buffer.getInt(),
                List(2) { buffer.getFloat() }, buffer.getInt(),
            )
        }
    }

    private class Drawn(val middle: List<Double>, val radius: Double, val colour: Int)

    private fun sparks(): List<Drawn> = vertices().chunked(6).map { corners ->
        Drawn(List(3) { axis -> corners.sumOf { it.place[axis].toDouble() } / 6 }, (corners[2].place[1] - corners[3].place[1]) / 2.0, corners[0].colour)
    }

    private fun indices(): IntArray {
        val buffer = batch.indices.duplicate().order(ByteOrder.nativeOrder())
        return IntArray(buffer.remaining() / 4) { buffer.getInt() }
    }

    private fun assertNothing(what: String, batch: NewYearFireworkScene3DBatch = this.batch) {
        assertEquals(what, 0, batch.vertexCount)
        assertEquals(what, 0, batch.indexCount)
        assertEquals(what, 0, batch.cueCount)
        assertEquals(what, 0, batch.vertices.remaining())
        assertEquals(what, List(6) { 0f }, batch.box())
    }

    private fun NewYearFireworkScene3DBatch.box() = listOf(minX, minY, minZ, maxX, maxY, maxZ)

    // region The vertices

    @Test fun aVertex_isLaidOutAsTheMapsOwn() {
        assertEquals(36, Scene3DAsset.VERTEX_STRIDE_BYTES)
        assertEquals(GameCoreNative.VERTEX_3D_BYTES, Scene3DAsset.VERTEX_STRIDE_BYTES)
        assertTrue(batch.vertices.isDirect && batch.indices.isDirect)
        assertEquals(ByteOrder.nativeOrder(), batch.vertices.order())
        assertEquals(ByteOrder.nativeOrder(), batch.indices.order())

        batch.show(tower.let { shell(it) { true } }.bloomMillis + 1_000, listOf(tower), south(tower, 1_000.0))
        val all = vertices()
        assertTrue(all.size > 600)
        assertEquals(all.size, batch.vertexCount)
        for ((number, vertex) in all.withIndex()) {
            assertEquals(4, vertex.surface)
            assertEquals(listOf(0f, 0f), vertex.uv)
            assertEquals(0xFF, vertex.colour ushr 24)
            // The normal of a tangent frame is its quaternion's z axis: here, the way the corner points.
            val (x, y, z, w) = vertex.tangent
            assertEquals(1f, x * x + y * y + z * z + w * w, 1e-3f)
            assertTrue(w >= 0)
            val normal = listOf(2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y))
            val corner = number % 6
            val expected = List(3) { if (it == corner / 2) (if (corner % 2 == 0) 1f else -1f) else 0f }
            for (axis in 0..2) assertEquals("corner $corner", expected[axis], normal[axis], 1e-3f)
        }
    }

    @Test fun everySpark_isAnOctahedronClosedAndSeenFromOutside() {
        val now = shell(dadaocheng) { it.pattern == FireworkPattern.PEONY }.bloomMillis + 900
        batch.show(now, listOf(dadaocheng), south(dadaocheng, 800.0))
        val places = vertices().map { it.place }
        val faces = indices().take(batch.indexCount).chunked(3)
        assertEquals(places.size / 6 * 8, faces.size)
        for ((spark, eight) in faces.chunked(8).withIndex()) {
            val middle = sparks()[spark].middle
            val radius = sparks()[spark].radius
            val edges = HashSet<Pair<Int, Int>>()
            for (face in eight) {
                val (a, b, c) = face
                assertTrue(face.all { it / 6 == spark })
                assertTrue(edges.add(a to b) && edges.add(b to c) && edges.add(c to a))
                val u = List(3) { places[b][it] - places[a][it].toDouble() }
                val v = List(3) { places[c][it] - places[a][it].toDouble() }
                val out = listOf(u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
                assertTrue(out.indices.sumOf { out[it] * (places[a][it] - middle[it]) } > 0)
            }
            assertEquals(24, edges.size)
            assertTrue(edges.all { (from, to) -> (to to from) in edges })
            for (corner in 0 until 6) {
                val off = List(3) { places[spark * 6 + corner][it] - middle[it] }
                assertEquals(radius, sqrt(off.sumOf { it * it }), 2e-2)
            }
            if (spark == 20) break
        }
    }

    @Test fun theIndices_neverChange_andNeverPassTheBudget() {
        val first = indices()
        assertEquals(NewYearFireworkScene3DBatch.MOST_INDICES, first.size)
        assertEquals(768 * 24, first.size)
        assertEquals(768 * 6, NewYearFireworkScene3DBatch.MOST_VERTICES)
        assertEquals((0 until NewYearFireworkScene3DBatch.MOST_VERTICES).toSet(), first.toSet())
        for (count in 1..768) assertTrue(first.take(count * 24).drop((count - 1) * 24).all { it in (count - 1) * 6 until count * 6 })
        batch.show(later + 3_000, listOf(tower), south(tower, 900.0))
        assertTrue(first.contentEquals(indices()))
    }

    @Test fun throughAWholeNight_theBudgetHolds_andTheBoxFits() {
        val both = with(tower.centre) { copy(x = (x + dadaocheng.centre.x) / 2, z = (z + dadaocheng.centre.z) / 2) }
        val between = SpeedSense3D.Eye(both.x, 700.0, both.z, tower.centre.x, 300.0, tower.centre.z)
        val scenes = listOf(
            listOf(tower) to south(tower, 700.0), listOf(harbour) to south(harbour, 1_500.0), stages(CameraMapRegion.TAIWAN) to between,
        )
        for (tier in listOf(null, Map3DRideTier.LIGHT)) for ((stages, camera) in scenes) {
            var most = 0
            for (now in later until later + 40_000 step 90) {
                batch.show(now, stages, camera, tier = tier)
                most = maxOf(most, batch.vertexCount)
                assertEquals(batch.vertexCount * 36, batch.vertices.remaining())
                assertEquals(batch.vertexCount * 4, batch.indexCount)
                if (batch.vertexCount == 0) {
                    assertEquals(List(6) { 0f }, batch.box())
                    continue
                }
                assertTrue(indices().take(batch.indexCount).max() < batch.vertexCount)
                val places = vertices().map { it.place }
                assertTrue(places.all { place -> place.all { it.isFinite() } })
                assertEquals(List(3) { axis -> places.minOf { it[axis] } } + List(3) { axis -> places.maxOf { it[axis] } }, batch.box())
            }
            assertTrue("$most", most in 1_000..engine.mostSparks(tier) * 6)
        }
    }

    @Test fun aSpark_shrinksAsItGoesOut_andNeverTurnsDark() {
        val willow = shell(dadaocheng) { it.pattern == FireworkPattern.WILLOW && it.index == 1 }
        val camera = south(dadaocheng, 1_000.0)
        val buffer = FloatArray(engine.MOST_SPARKS * engine.SPARK_FLOATS)
        val eye = FireworkPoint(camera.x, camera.y, camera.z)
        val biggest = ArrayList<Double>()
        for (age in listOf(700L, 2_600L, 3_400L, 4_000L)) {
            val now = willow.bloomMillis + age
            batch.show(now, listOf(dadaocheng), camera)
            val count = engine.write(FireworkMode.GALA, listOf(dadaocheng), eye, now, null, buffer)
            val lit = (0 until count).map { it * 8 }.filter { buffer[it + 7] > 0f }
            assertEquals(lit.size, sparks().size)
            for ((spark, i) in sparks().zip(lit)) {
                val light = buffer[i + 7]
                for (axis in 0..2) assertEquals(buffer[i + axis].toDouble(), spark.middle[axis], 1e-2)
                assertEquals(buffer[i + 3] / 2.0 * sqrt(light.toDouble()), spark.radius, 1e-2)
                for (channel in 0..2) {
                    val own = buffer[i + 4 + channel]
                    val expected = ((own + (1 - own) * 0.35f * light) * 255).roundToInt()
                    val drawn = spark.colour shr (8 * channel) and 0xFF
                    assertEquals(expected.toDouble(), drawn.toDouble(), 1.0)
                    assertTrue(drawn >= (own * 255).toInt())
                }
            }
            biggest += sparks().maxOf { it.radius }
        }
        assertEquals(engine.SPARK_SIZE / 2, biggest.first(), 1e-2)
        assertTrue("$biggest", biggest.zipWithNext().all { (then, later) -> later < then })
        assertTrue("$biggest", biggest.last() < 0.2)
    }

    // endregion
    // region Where

    @Test fun everyMapsShows_standWhereTheyAreOnTheEarth() {
        for (map in anchors.keys) {
            val frame = frame(map)
            for (stage in stages(map)) {
                val opened = shell(stage) { it.pattern != FireworkPattern.TOWER_CASCADE && it.index == 0 || stage.tower != null }
                batch.show(opened.bloomMillis + 1_500, listOf(stage), south(stage, 1_500.0))
                assertTrue("$map ${stage.show}", batch.vertexCount > 0)
                for (spark in sparks()) {
                    val latitude = frame.latitude(spark.middle[2])
                    val longitude = frame.longitude(spark.middle[0])
                    val off = stage.show.places.minOf {
                        hypot((latitude - it.latitude) * 111_000, (longitude - it.longitude) * 111_000 * cos(Math.toRadians(latitude)))
                    }
                    // A shell's own way off its point, and its reach; the scene's metres are those of the map's middle.
                    assertTrue("$map ${stage.show} $off", off < 300)
                    assertTrue("${stage.show} ${spark.middle[1]}", spark.middle[1] in ground..ground + 520)
                }
            }
        }
    }

    @Test fun taipei101sJets_openFloorByFloor_roundTheTower() {
        val jets = shell(tower) { it.pattern == FireworkPattern.TOWER_CASCADE }
        val camera = south(tower, 1_000.0)
        val foot = tower.tower!!
        for (age in 0L..750L step 50) {
            batch.show(jets.bloomMillis + age, listOf(tower), camera)
            val near = sparks().filter { hypot(it.middle[0] - foot.x, it.middle[2] - foot.z) < 80 && it.middle[1] > ground + 170 }
            val floors = near.map { ((it.middle[1] - ground - engine.LOWEST_JET) / ((engine.HIGHEST_JET - engine.LOWEST_JET) / 7)).roundToInt() }
            assertEquals("$age", (0..(age / 100).toInt().coerceAtMost(7)).toSet(), floors.toSet())
            for (floor in floors.toSet()) assertEquals(24, floors.count { it == floor })
        }
        val tall = sparks().filter { hypot(it.middle[0] - foot.x, it.middle[2] - foot.z) < 80 }.map { it.middle[1] - ground }
        assertEquals(engine.HIGHEST_JET, tall.max(), 1.0)
        assertTrue(tall.min() in engine.LOWEST_JET - 10..engine.LOWEST_JET)
        // On every side of it.
        for (east in listOf(-1, 1)) for (south in listOf(-1, 1)) {
            assertTrue(sparks().any { (it.middle[0] - foot.x) * east in 5.0..80.0 && (it.middle[2] - foot.z) * south in 5.0..80.0 })
        }
    }

    // endregion
    // region Twelve kilometres

    @Test fun pastTwelveKilometres_nothingIsDrawnOrHeard() {
        val opened = shell(dadaocheng) { true }
        val now = opened.bloomMillis + 500
        batch.show(now, listOf(dadaocheng), south(dadaocheng, 12_000.0))
        assertTrue(batch.vertexCount > 0)
        batch.show(now, listOf(dadaocheng), south(dadaocheng, 12_000.1))
        assertNothing("just past")
        batch.show(now, listOf(dadaocheng), south(dadaocheng, 90_000.0))
        assertNothing("far")
        assertEquals(12_000.0, NewYearFireworkScene3DBatch.RANGE_METRES, 0.0)
    }

    /** The harbour's two barges are 1.3 km apart: from beyond the one, the show is in range and the other's shells are not. */
    @Test fun aShellPastTwelveKilometres_isLeftOut_thoughItsShowIsNot() {
        val far = shell(harbour) { it.index == 1 && it.bloom.x > harbour.centre.x + 500 && it.pattern == FireworkPattern.PEONY }
        val eye = harbour.centre.copy(x = harbour.centre.x - 11_990)
        val camera = SpeedSense3D.Eye(eye.x, eye.y, eye.z, eye.x + 1, eye.y, eye.z)
        assertTrue(harbour.centre.distanceTo(eye) < 12_000 && far.bloom.distanceTo(eye) > 12_300)
        batch.show(far.bloomMillis, listOf(harbour), camera)
        assertFalse(batch.heard.any { abs(it.distanceMetres - far.bloom.distanceTo(eye)) < 1 })
        var drawn = 0
        for (now in later until later + 40_000 step 200) {
            batch.show(now, listOf(harbour), camera)
            drawn += sparks().size
            assertTrue(sparks().all { FireworkPoint(it.middle[0], it.middle[1], it.middle[2]).distanceTo(eye) <= 12_000.01 })
            assertTrue(batch.heard.all { it.distanceMetres <= 6_000 })
        }
        assertTrue(drawn > 0)
    }

    /** Decision 2419: seen from twice as far as before, heard from no farther. */
    @Test fun fromSixToTwelveKilometres_aShellIsSeen_andNotHeard() {
        val opened = lone(dadaocheng)
        for ((metres, heard) in listOf(5_500.0 to true, 6_500.0 to false, 11_000.0 to false)) {
            NewYearFireworkScene3DBatch().let { batch ->
                batch.show(opened.bloomMillis + 100, listOf(dadaocheng), south(dadaocheng, metres))
                assertTrue("$metres", batch.vertexCount > 0)
                assertEquals("$metres", heard, batch.cueCount > 0)
            }
        }
        assertEquals(6_000.0, NewYearFireworkScene3DBatch.HEARD_METRES, 0.0)
    }

    /** Decision 2419: the batch knows midnight by the clock it is shown: an empty sky before it, the finale after it. */
    @Test fun midnight_isTheClocksOwn() {
        val midnight = at("2027-01-01T00:00:00")
        for (after in -9_900L until 0L step 300L) {
            batch.show(midnight + after, listOf(dadaocheng), south(dadaocheng, 900.0))
            assertNothing("$after")
        }
        var most = 0
        for (after in 0L until 60_000L step 100L) {
            batch.show(midnight + after, listOf(dadaocheng), south(dadaocheng, 900.0))
            most = maxOf(most, batch.vertexCount / 6)
        }
        assertTrue("$most", most in 300..engine.MOST_SPARKS)
    }

    @Test fun aShellAcrossTheEdge_isCutSparkBySpark() {
        val across = lone(dadaocheng) { it.pattern == FireworkPattern.PEONY && it.bloom.z < dadaocheng.centre.z - 20 }
        val eye = across.bloom.copy(z = across.bloom.z + 12_000)
        assertTrue(dadaocheng.centre.distanceTo(eye) < 12_000)
        fun drawn(z: Double): Int {
            batch.show(across.bloomMillis + 300, listOf(dadaocheng), SpeedSense3D.Eye(eye.x, eye.y, z, eye.x, eye.y, z - 1))
            return batch.vertexCount / 6
        }
        assertEquals(192, drawn(eye.z - 100))
        assertTrue("${drawn(eye.z)}", drawn(eye.z) in 60..130)
    }

    // endregion
    // region Left and right

    @Test fun theSide_isTheCamerasOwn() {
        val here = SpeedSense3D.Eye(1_000.0, 50.0, -300.0, 1_000.0, 50.0, -400.0)
        fun to(east: Double, up: Double, south: Double) =
            NewYearFireworkScene3DBatch.pan(here, FireworkPoint(here.x + east, here.y + up, here.z + south))
        // Looking north: east is right.
        assertEquals(1f, to(500.0, 0.0, 0.0), 1e-6f)
        assertEquals(-1f, to(-500.0, 0.0, 0.0), 1e-6f)
        assertEquals(0f, to(0.0, 0.0, -500.0), 1e-6f)
        assertEquals(0f, to(0.0, 0.0, 500.0), 1e-6f)
        assertEquals(0f, to(0.0, 500.0, 0.0), 1e-6f)
        assertEquals(sqrt(0.5f), to(500.0, 0.0, -500.0), 1e-6f)
        assertEquals(-0.6f, to(-300.0, 0.0, -400.0), 1e-6f)
        assertEquals(0.6f, to(300.0, 400.0, 0.0), 1e-6f)

        // Leaning all the way over to the right, down is on its right.
        val over = here.copy(upX = 1.0, upY = 0.0)
        assertEquals(-1f, NewYearFireworkScene3DBatch.pan(over, FireworkPoint(here.x, here.y + 80, here.z)), 1e-6f)

        // Round the compass, as FilamentMap3D turns: the eye stands behind the target by the yaw.
        for (degrees in 0 until 360 step 15) for (bearing in 0 until 360 step 15) {
            val yaw = Math.toRadians(degrees.toDouble())
            val camera = SpeedSense3D.Eye(-900 * sin(yaw), 500.0, 900 * cos(yaw), 0.0, 0.0, 0.0)
            val way = Math.toRadians(bearing.toDouble())
            val shell = FireworkPoint(camera.x + 700 * sin(way), 500.0, camera.z - 700 * cos(way))
            assertEquals(sin(way - yaw), NewYearFireworkScene3DBatch.pan(camera, shell).toDouble(), 1e-6)
        }
    }

    @Test fun theSide_isAlwaysANumberFromMinusOneToOne() {
        val point = FireworkPoint(300.0, 200.0, 0.0)
        val here = SpeedSense3D.Eye(0.0, 0.0, 0.0, 0.0, 0.0, -1.0)
        assertEquals("upside down", -NewYearFireworkScene3DBatch.pan(here, point), NewYearFireworkScene3DBatch.pan(here.copy(upY = -1.0), point), 0f)
        assertEquals("at the ear", 0f, NewYearFireworkScene3DBatch.pan(here, FireworkPoint(0.0, 0.0, 0.0)), 0f)
        assertEquals("straight down", 0f, NewYearFireworkScene3DBatch.pan(here.copy(targetY = -5.0, targetZ = 0.0), point), 0f)
        assertEquals("nowhere", 0f, NewYearFireworkScene3DBatch.pan(here.copy(targetZ = 0.0), point), 0f)
        for (wild in listOf(Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, Double.MAX_VALUE, -1e200)) {
            for (camera in listOf(here.copy(targetX = wild), here.copy(upY = wild), here.copy(x = wild), here.copy(targetZ = wild, upX = wild))) {
                assertTrue(NewYearFireworkScene3DBatch.pan(camera, point) in -1f..1f)
            }
            assertTrue(NewYearFireworkScene3DBatch.pan(here, FireworkPoint(wild, 1.0, wild)) in -1f..1f)
        }
    }

    @Test fun aShowOnTheRight_isHeardOnTheRight_andTurnedRound_onTheLeft() {
        val opened = shell(dadaocheng) { true }
        val bloom = opened.bloom
        // West of it, looking north, and then south.
        val north = SpeedSense3D.Eye(bloom.x - 1_200, bloom.y, bloom.z + 500, bloom.x - 1_200, bloom.y, bloom.z - 500)
        batch.show(opened.bloomMillis, listOf(dadaocheng), north)
        assertEquals(1_200 / 1_300.0, batch.cue(0).pan.toDouble(), 1e-6)
        assertEquals(1_300.0, batch.cue(0).distanceMetres, 1e-6)
        val other = NewYearFireworkScene3DBatch()
        other.show(opened.bloomMillis, listOf(dadaocheng), north.copy(targetZ = bloom.z + 1_500))
        assertEquals(-1_200 / 1_300.0, other.cue(0).pan.toDouble(), 1e-6)
    }

    // endregion
    // region Heard once

    @Test fun eachShell_isHeardOnce_howeverTheFramesFall() {
        val camera = south(tower, 1_200.0)
        val until = later + 60_000
        val expected = (later / engine.GALA_EVERY - 1..until / engine.GALA_EVERY + 1)
            .flatMap { engine.salvo(FireworkMode.GALA, tower, it) }.filter { it.bloomMillis in later + 1 until until - 1_000 }
        assertTrue(expected.size > 12)
        for (step in listOf(1L, 8L, 16L, 33L, 250L, 999L)) {
            val batch = NewYearFireworkScene3DBatch()
            val given = ArrayList<Pair<Long, FireworkPattern>>()
            for (now in later - 999 until until step step) {
                // The synth's clock began at another moment than the device's.
                batch.show(now, listOf(tower), camera, clock = (now - later) / 1_000.0 + 50)
                for (cue in batch.heard) {
                    val opened = later + ((cue.triggerTimeSec - 50) * 1_000).roundToInt()
                    assertTrue("$step", opened <= now && now - opened < step.coerceAtLeast(2) + 1)
                    assertEquals(1.0, cue.intensity, 0.0)
                    given += opened to cue.pattern
                }
            }
            val inside = given.filter { (opened, _) -> opened in later + 1 until until - 1_000 }
            assertEquals("$step", expected.map { it.bloomMillis to it.pattern }.sortedBy { it.first }, inside.sortedBy { it.first })
        }
    }

    @Test fun theSameMoment_twice_isHeardOnce_andTheMeshStays() {
        val opened = shell(dadaocheng) { true }
        val camera = south(dadaocheng, 1_000.0)
        batch.show(opened.bloomMillis - 1, listOf(dadaocheng), camera)
        assertEquals("not before it opens", 0, batch.cueCount)
        assertTrue(batch.vertexCount > 0)
        batch.show(opened.bloomMillis, listOf(dadaocheng), camera)
        assertEquals(1, batch.cueCount)
        assertEquals(opened.bloomMillis / 1_000.0, batch.cue(0).triggerTimeSec, 1e-6)
        assertEquals(opened.pattern, batch.cue(0).pattern)
        val drawn = sparks().map { it.middle }
        batch.show(opened.bloomMillis, listOf(dadaocheng), camera)
        assertEquals(0, batch.cueCount)
        assertEquals(drawn, sparks().map { it.middle })
        assertThrows(IllegalArgumentException::class.java) { batch.cue(0) }
        assertThrows(IllegalArgumentException::class.java) { batch.cue(-1) }
    }

    @Test fun theClockPutBack_playsThemAgain_butASmallCorrectionDoesNot() {
        val opened = shell(dadaocheng) { true }
        val camera = south(dadaocheng, 1_000.0)
        fun cues(now: Long): Int {
            batch.show(now, listOf(dadaocheng), camera)
            return batch.cueCount
        }
        assertEquals(1, cues(opened.bloomMillis + 5))
        // Set right by a few milliseconds, and by just a second: the same shell opens again and stays silent.
        assertEquals(0, cues(opened.bloomMillis - 3))
        assertEquals(0, cues(opened.bloomMillis + 2))
        assertEquals(0, cues(opened.bloomMillis - 995))
        assertEquals(0, cues(opened.bloomMillis + 5))
        // By more than that: another night's show, or this one from before.
        assertEquals(0, cues(opened.bloomMillis - 996))
        assertEquals(1, cues(opened.bloomMillis + 1))
        assertEquals(0, cues(opened.bloomMillis + 2))
        // Little by little counts as well, once it comes to more than that.
        assertEquals(0, cues(opened.bloomMillis - 600))
        assertEquals(0, cues(opened.bloomMillis - 1_200))
        assertEquals(1, cues(opened.bloomMillis))
        // A whole day back: once again, and still only once.
        cues(opened.bloomMillis + 86_400_000)
        assertEquals(1, cues(opened.bloomMillis))
        assertEquals(0, cues(opened.bloomMillis + 1))
    }

    @Test fun whatOpenedWhileAway_isNotMadeUpFor() {
        val opened = shell(dadaocheng) { it.index == 1 && it.pattern == FireworkPattern.WILLOW }
        fun cues(age: Long): List<Double> {
            val batch = NewYearFireworkScene3DBatch()
            batch.show(opened.bloomMillis + age, listOf(dadaocheng), south(dadaocheng, 1_000.0), clock = 80.0)
            return batch.heard.map { it.triggerTimeSec }
        }
        assertTrue(cues(999).any { abs(it - 79.001) < 1e-9 })
        assertTrue(cues(1_000).none { abs(it - 79.0) < 1e-9 })
    }

    @Test fun moreThanAFrameHolds_comeInTheNext_andNoneTwice() {
        // Twelve shows at one place, at a salvo when the most of them open within the same second.
        val many = FireworkShow.entries.filter { it.tower == null }.take(12).map { FireworkStage(it, listOf(dadaocheng.points[0]), null) }
        val first = later / engine.GALA_EVERY
        val shells = (first until first + 1_000 step 4).map { salvo -> many.flatMap { engine.salvo(FireworkMode.GALA, it, salvo) } }
            .maxBy { all -> all.maxOf { last -> all.count { last.bloomMillis - it.bloomMillis in 0..990 } } }
        fun open(now: Long) = shells.filter { now - it.bloomMillis in 0..990 }
        val now = shells.map { it.bloomMillis }.maxBy { open(it).size }
        val expected = open(now).map { (now - it.bloomMillis).toInt() }.sorted()
        assertTrue("${expected.size}", expected.size > 32)
        val given = ArrayList<Int>()
        repeat(6) { again ->
            batch.show(now, many, south(dadaocheng, 1_000.0), clock = 0.0)
            assertEquals((expected.size - again * 16).coerceIn(0, NewYearFireworkScene3DBatch.MOST_CUES), batch.cueCount)
            given += batch.heard.map { (-it.triggerTimeSec * 1_000).roundToInt() }
        }
        assertEquals(expected, given.sorted())
        assertTrue(batch.vertexCount <= NewYearFireworkScene3DBatch.MOST_VERTICES)
    }

    // endregion
    // region Nothing at all

    @Test fun switchedOff_orStill_orByDay_orAnotherDay_thereIsNothing() {
        val opened = lone(dadaocheng)
        val camera = south(dadaocheng, 1_000.0)
        val now = opened.bloomMillis + 300
        val off = mapOf(
            "the switch" to night.copy(festiveDecorationsEnabled = false),
            "Reduce Motion" to night.copy(reduceMotion = true),
            "by day" to night.copy(isNight = false),
        )
        for ((what, conditions) in off) {
            val batch = NewYearFireworkScene3DBatch()
            batch.show(now, listOf(dadaocheng), camera, conditions)
            assertNothing(what, batch)
            // Turned on in the same second: at once. And off again: at once.
            batch.show(now + 1, listOf(dadaocheng), camera)
            assertTrue(what, batch.vertexCount > 0 && batch.cueCount == 1)
            batch.show(now + 2, listOf(dadaocheng), camera, conditions)
            assertNothing(what, batch)
        }
        batch.show(now, listOf(dadaocheng), camera)
        assertTrue(batch.vertexCount > 0)
        for (day in listOf("2026-12-25T23:59:59", "2027-01-07T00:00:00", "2027-07-01T21:00:00")) {
            for (later in 0L..50_000 step 2_500) {
                batch.show(at(day) - 50_000 * (if (day.startsWith("2026")) 1 else 0) + later, listOf(dadaocheng), camera)
                assertNothing(day)
            }
        }
        batch.show(now, emptyList(), camera)
        assertNothing("no shows on this map")
    }

    @Test fun theShow_beginsAtSix_onTheSecond() {
        val six = at("2026-12-31T18:00:00")
        val zone = ZoneId.of("Asia/Tokyo")
        val camera = south(dadaocheng, 5_000.0)
        // 5 km off there are no surprises, only the show.
        for (now in six - 20_000 until six step 100) {
            batch.show(now, listOf(dadaocheng), camera)
            assertNothing("$now")
        }
        var seen = false
        for (now in six until six + 10_000 step 100) {
            batch.show(now, listOf(dadaocheng), camera)
            seen = seen || batch.vertexCount > 0
        }
        assertTrue(seen)
        // In another zone it has been on for an hour.
        val drawn = (six - 10_000 until six step 100).count { now ->
            batch.show(now, listOf(dadaocheng), camera)
            assertNothing("$now")
            batch.update(now, 0.0, zone, night, listOf(dadaocheng), camera)
            batch.vertexCount > 0
        }
        assertTrue(drawn > 0)
    }

    // endregion
    // region What is not a number

    @Test fun whatIsNotANumber_drawsAndSoundsNothing() {
        val opened = lone(dadaocheng)
        val now = opened.bloomMillis + 300
        val here = south(dadaocheng, 1_000.0)
        for (wild in listOf(Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY)) {
            for (camera in listOf(here.copy(x = wild), here.copy(y = wild), here.copy(z = wild))) {
                batch.show(now, listOf(dadaocheng), camera)
                assertNothing("$camera")
            }
            batch.show(now, listOf(dadaocheng), here, clock = wild)
            assertTrue("$wild", batch.vertexCount > 0)
            assertEquals("$wild", 0, batch.cueCount)
            for (point in listOf(FireworkPoint(wild, 0.0, 0.0), FireworkPoint(0.0, wild, 0.0), FireworkPoint(0.0, 0.0, wild))) {
                batch.show(now, listOf(FireworkStage(FireworkShow.DADAOCHENG, listOf(point), null)), here)
                assertNothing("$point")
            }
            // A tower's foot nowhere, its launch point where it is: the show is in range, its shells are not.
            batch.show(shell(tower) { true }.bloomMillis + 300, listOf(FireworkStage(tower.show, tower.points, FireworkPoint(wild, wild, wild))), south(tower, 900.0))
            assertNothing("the tower at $wild")
        }
        // None of that has used up the shell's one boom.
        batch.show(now, listOf(dadaocheng), here)
        assertEquals(1, batch.cueCount)
        for (moment in listOf(Long.MIN_VALUE, -1L, 0L, Long.MAX_VALUE)) {
            batch.show(moment, listOf(dadaocheng), here)
            assertTrue(batch.vertexCount <= NewYearFireworkScene3DBatch.MOST_VERTICES)
        }
    }

    // endregion
    // region Nothing made anew

    @Test fun theBuffers_areMadeOnce_andAFramesVerticesOutliveTheNextTwo() {
        val camera = south(tower, 1_000.0)
        val now = shell(tower) { true }.bloomMillis + 500
        val buffers = (0 until 6).map {
            batch.show(now + it * 16, listOf(tower), camera)
            batch.vertices
        }
        for (index in 0 until 3) assertSame(buffers[index], buffers[index + 3])
        assertEquals(3, NewYearFireworkScene3DBatch.FRAMES)
        for (index in 1 until 3) assertNotSame(buffers[0], buffers[index])
        assertNotSame(buffers[1], buffers[2])
        assertSame(batch.indices, batch.indices)

        val given = batch.vertices
        val before = vertices(given).map { it.place }
        for (step in 1..2) {
            batch.show(now + 1_000 + step * 16, listOf(tower), camera)
            assertEquals(before, vertices(given).map { it.place })
        }
        assertNotEquals(before, vertices().map { it.place })
    }

    // endregion
}

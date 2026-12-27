package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.PI_FLOAT
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.atan2f
import io.github.a91453.railwaygame.Map3DFollowEngine.cosf
import io.github.a91453.railwaygame.Map3DFollowEngine.sinf
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight

/** Decision 2320: iOS's own cases (`PhotoPostcardSightlineTests.swift`, decision 2315) with the same numbers. */
class PhotoPostcardSightlineEngineTest {
    /** A tower 100 m tall and 20 m wide at the scene's middle. */
    private val tower = Sight.Landmark.of("tower", Point.ZERO, 100f, 20f)
    private val eye = Point(0f, 2f, 400f)

    private fun track(x: Float, z: Float, y: Float = 2f) = Sight.Viewpoint(Point(x, y, z), Sight.Place.TRACK)

    private fun box(id: String, x: ClosedFloatingPointRange<Float>, z: ClosedFloatingPointRange<Float>, tall: Float) =
        Sight.Occluder.of(id, Point(x.start, 0f, z.start), Point(x.endInclusive, tall, z.endInclusive))

    private fun step(vararg boxes: Sight.Occluder): Sight.Sidestep? = Sight.obstruction(tower, eye, boxes.toList())!!.sidestep

    // Where it stands

    @Test
    fun distanceIsOnTheGroundAndBearingIsACompass() {
        assertEquals(500f, Sight.distance(Point(300f, 500f, 400f), tower), 0.001f)
        // North is −z, east +x.
        val around = listOf(
            Point(0f, 0f, 100f) to 0f, Point(-100f, 0f, 100f) to 45f, Point(-100f, 0f, 0f) to 90f,
            Point(0f, 0f, -100f) to 180f, Point(100f, 0f, 0f) to 270f, Point(100f, 0f, 100f) to 315f,
        )
        for ((from, bearing) in around) assertEquals(bearing, Sight.bearing(from, tower), 0.001f)
        assertEquals(0f, Sight.bearing(Point(0f, 80f, 0f), tower), 0f)
        for (hair in listOf(1e-3f, 1e-6f, 1e-9f)) {
            val bearing = Sight.bearing(Point(hair, 0f, 1_000f), tower)
            assertTrue("$bearing", bearing >= 0f && bearing < 360f)
        }
    }

    // The lens

    @Test
    fun theIdealLensFillsThreeFifthsOfThePicture() {
        for (distance in listOf(100f, 236f, 580f, 900f)) {
            val plan = Sight.plan(tower, track(0f, distance))
            assertEquals(0.144f * distance, plan.idealFocalLength, 0.001f)
            assertEquals(0.6f * plan.lens.focalLength / plan.idealFocalLength, plan.share, 0.0001f)
        }
        assertEquals(PhotoLensPreset.TELEPHOTO, Sight.plan(tower, track(0f, 580f)).lens)
    }

    @Test
    fun aWideLandmarkIsFramedByItsWidthAndThePicturesShape() {
        val hall = Sight.Landmark.of("hall", Point.ZERO, 20f, 200f)
        assertEquals(72f, Sight.plan(hall, track(0f, 500f), aspect = 2f).idealFocalLength, 0.01f)
        val upright = Sight.plan(hall, track(0f, 500f), aspect = 0.5f)
        assertEquals(18f, upright.idealFocalLength, 0.01f)
        assertEquals("18 mm is nearer 14 than 24, by ratio", PhotoLensPreset.ULTRA_WIDE, upright.lens)
    }

    @Test
    fun theLensIsTheNearestByRatioAndHeldAtTheEnds() {
        for (lens in PhotoLensPreset.entries) assertEquals(lens, Sight.nearestLens(lens.focalLength.toFloat()))
        val cases = listOf(
            0 to 14, -5 to 14, 18 to 14, 19 to 24, 28 to 24, 30 to 35, 41 to 35, 42 to 50, 65 to 50, 66 to 85, 107 to 85,
            108 to 135, 164 to 135, 165 to 200, 5_000 to 200,
        )
        for ((focal, lens) in cases) assertEquals("$focal mm", lens, Sight.nearestLens(focal.toFloat()).focalLength)
    }

    @Test
    fun theDistanceForALensComesBackToThatLens() {
        for (lens in PhotoLensPreset.entries) {
            val distance = Sight.distanceFor(lens, tower)
            assertEquals(lens.focalLength * 100 / 14.4f, distance, 0.01f)
            val plan = Sight.plan(tower, track(0f, distance))
            assertEquals(lens, plan.lens)
            assertEquals(Sight.COMFORTABLE_SHARE, plan.share, 0.0001f)
        }
        // Never inside a wide landmark.
        val hall = Sight.Landmark.of("hall", Point.ZERO, 5f, 200f)
        assertEquals(105f, Sight.distanceFor(PhotoLensPreset.ULTRA_WIDE, hall, 2.16f), 0f)
    }

    @Test
    fun sizesAndPlacesThatAreNoneStillGiveAPlan() {
        val none = Sight.Landmark.of("none", Point.ZERO, Float.NaN, -3f)
        assertEquals(1f, none.height, 0f)
        assertEquals(1f, none.width, 0f)
        val over = Sight.plan(tower, track(0f, 0f, y = 300f), 0f, listOf(box("a", 5f..6f, 5f..6f, 9f)))
        assertEquals(0f, over.distance, 0f)
        assertEquals(PhotoLensPreset.ULTRA_WIDE, over.lens)
        assertTrue(over.idealFocalLength.isFinite() && over.share.isFinite())
        assertNull(over.obstruction)
    }

    // The window or the free camera

    @Test
    fun aTrainsWindowSeesAKilometreInTheOpen() {
        assertEquals(Sight.Mode.TRAIN_WINDOW, Sight.mode(1_000f, Sight.Place.TRACK))
        assertEquals(Sight.Mode.FREE_CAMERA, Sight.mode(1_000.5f, Sight.Place.TRACK))
        assertEquals(Sight.Mode.FREE_CAMERA, Sight.mode(50f, Sight.Place.UNDERGROUND_TRACK))
        assertEquals(Sight.Mode.FREE_CAMERA, Sight.mode(50f, Sight.Place.FREE))
    }

    // What stands in the way

    @Test
    fun onlyWhatIsNearerAndTallEnoughHidesTheLandmark() {
        // The line climbs from 2 m at the eye (z 400) to 50 m: 26 m halfway.
        fun hidden(box: Sight.Occluder) = Sight.obstruction(tower, eye, listOf(box))?.occluder
        assertEquals("slab", hidden(box("slab", -20f..20f, 190f..210f, 60f)))
        assertNull(hidden(box("low", -20f..20f, 190f..210f, 20f)))
        assertNull(hidden(box("behind", -20f..20f, -80f..-40f, 300f)))
        assertNull("behind the camera", hidden(box("back", -20f..20f, 420f..460f, 300f)))
        assertNull(hidden(box("beside", 5f..40f, 190f..210f, 300f)))
        assertNull("a face along the line hides nothing", hidden(box("touching", 0f..40f, 190f..210f, 300f)))
        assertNull("its own box", hidden(box("tower", -10f..10f, 190f..210f, 300f)))
        assertNull("a part of the landmark's own block", hidden(box("foot", -10f..10f, -10f..9f, 300f)))
    }

    @Test
    fun theNearestOfTwoIsNamedWhateverTheOrder() {
        val near = box("near", -20f..20f, 290f..310f, 60f)
        val far = box("far", -20f..20f, 90f..110f, 90f)
        val twin = box("another", -20f..20f, 290f..310f, 60f)
        for (boxes in listOf(listOf(near, far), listOf(far, near))) assertEquals("near", Sight.obstruction(tower, eye, boxes)?.occluder)
        for (boxes in listOf(listOf(near, twin), listOf(twin, near))) assertEquals("another", Sight.obstruction(tower, eye, boxes)?.occluder)
    }

    @Test
    fun theSidestepTakesTheShorterWayAndClearsTheView() {
        // Facing north, the right is east: this box reaches farther east.
        val east = box("east", -10f..60f, 190f..210f, 60f)
        val west = box("west", -60f..10f, 190f..210f, 60f)
        val left = step(east)!!
        val right = step(west)!!
        assertEquals(Sight.Side.LEFT, left.side)
        assertTrue("left of someone facing north is west", left.eye.x < 0f)
        assertEquals(atan2f(10f, 190f) * 180f / PI_FLOAT + 2f, left.degrees, 0.001f)
        assertEquals(Sight.Side.RIGHT, right.side)
        assertTrue(right.eye.x > 0f)
        assertEquals(left.degrees, right.degrees, 0.001f)
        for ((way, box) in listOf(left to east, right to west)) {
            assertEquals("as far as before", 400f, Sight.distance(way.eye, tower), 0.01f)
            assertEquals(eye.y, way.eye.y, 0f)
            assertNull(Sight.obstruction(tower, way.eye, listOf(box)))
        }
    }

    @Test
    fun theSidestepGoesRoundASecondBuildingToo() {
        val first = box("first", -10f..60f, 190f..210f, 60f)
        // Where the way left would come out, so the view is not clear there.
        val second = box("second", -40f..-12f, 190f..210f, 60f)
        val way = step(first, second)!!
        assertNull(Sight.obstruction(tower, way.eye, listOf(first, second)))
        assertTrue(way.degrees > atan2f(40f, 210f) * 180f / PI_FLOAT)
    }

    /** The answer is the same turned any way round the compass. */
    @Test
    fun everyDirectionIsTreatedAlike() {
        for (heading in 0 until 360 step 15) {
            val turn = heading * PI_FLOAT / 180f
            val from = Point(-sinf(turn) * 400f, 2f, cosf(turn) * 400f)
            val middle = from * 0.5f
            val block = Sight.Occluder.of("block", Point(middle.x - 15f, 0f, middle.z - 15f), Point(middle.x + 15f, 60f, middle.z + 15f))
            assertEquals(heading.toFloat(), Sight.bearing(from, tower), 0.01f)
            val way = Sight.obstruction(tower, from, listOf(block))!!.sidestep!!
            assertTrue("$heading°: ${way.degrees}", way.degrees in 5f..9.5f)
            assertNull("$heading°", Sight.obstruction(tower, way.eye, listOf(block)))
        }
    }

    @Test
    fun noWayRoundIsSaidSo() {
        val wall = Sight.obstruction(tower, eye, listOf(box("wall", -400f..400f, 190f..210f, 90f)))
        assertEquals(Sight.Obstruction("wall", null), wall)
        assertNull("round the landmark itself", step(box("dome", -60f..60f, -60f..60f, 90f)))
        // From inside a building the way is out of it.
        val inside = box("station", -20f..20f, 380f..420f, 30f)
        val out = step(inside)
        assertNotNull(out)
        assertNull(Sight.obstruction(tower, out!!.eye, listOf(inside)))
    }

    @Test
    fun namesCompareAsSwiftComparesThem() {
        assertEquals(0, Sight.nameOrder.compare("\u00E9", "e\u0301"))
        assertTrue("by code point, not by UTF-16 unit", Sight.nameOrder.compare("\uFF5E", "\uD83D\uDE83") < 0)
        assertTrue(Sight.nameOrder.compare("a", "ab") < 0)
    }

    @Test
    fun plansAnswerAsIosDoes() = PhotoPassportQuestions.assertAnswers("sight", PhotoPassportQuestions.sights)

    /** As [PhotoCameraPresetsEngineTest.theSwiftCodeIsTheOneThisMatches]. */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        val source = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/PhotoPostcardSightline.swift").readText()
        assertEquals("PhotoPostcardSightline.swift changed", "fbc544641b533e0e", PhotoPassportQuestions.lock(source))
    }
}

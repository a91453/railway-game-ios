package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.Ground
import io.github.a91453.railwaygame.Map3DFollowEngine.Camera
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.Viewport
import io.github.a91453.railwaygame.RailPassportOccluders.Corner
import io.github.a91453.railwaygame.RailPassportOccluders.Roof
import io.github.a91453.railwaygame.RailPassportPhotoEvaluator.Step
import io.github.a91453.railwaygame.RailPassportPhotoEvaluator.Surroundings
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight
import io.github.a91453.railwaygame.RailPassportPhotoEvaluator as Evaluator

/**
 * Decision 2323: what a camera shows of the postcards' landmarks, with iOS's own cases
 * (`RailPassportPhotoEvaluatorTests.swift`, decision 2322) and what its own code answered.
 */
class RailPassportPhotoEvaluatorTest {
    private val none = RailPassportProgress.EMPTY

    /** A camera at [eye] that looks at [target]. */
    private fun camera(eye: Point, target: Point, lens: PhotoLensPreset = PhotoLensPreset.STANDARD, viewport: Viewport = Viewport(1_200f, 800f)): Camera {
        val line = target - eye
        return Camera.of(target, line.length, StrictMath.atan2(line.x.toDouble(), -line.z.toDouble()).toFloat(), viewport)
            .copy(pitch = StrictMath.acos((-line.y / line.length).toDouble()).toFloat(), lens = lens.verticalFieldOfView)
    }

    /** The Fukuoka tower's postcard, at the scene's middle. */
    private val tower = Sight.Landmark.of("fukuoka-tower", Point.ZERO, 234f, 44f)
    private val south = Point(0f, 20f, 810f)
    private val facing by lazy { camera(south, tower.middle) }

    private fun step(camera: Camera, place: Sight.Place = Sight.Place.FREE, boxes: List<Sight.Occluder> = emptyList()): Step? =
        Evaluator.nearestGuidance(camera, place, Surroundings(listOf(tower)) { _, _ -> boxes }, none)?.step

    private fun isTaken(camera: Camera, boxes: List<Sight.Occluder> = emptyList()): Boolean =
        Evaluator.evaluateCapture(camera, Sight.Place.FREE, Surroundings(listOf(tower)) { _, _ -> boxes }, none).events.isNotEmpty()

    private fun landmark(place: RailPassportLandmarks.Place, foot: Point = Point.ZERO) = Sight.Landmark.of(place.id, foot, place.height, place.width)

    // Where they stand

    @Test
    fun allFortyNineLandmarksHaveAPlaceAndASize() {
        val places = RailPassportLandmarks.places
        assertEquals(PostcardCatalogue.spots.map { it.id }, places.map { it.id })
        assertEquals(49, places.size)
        for (place in places) {
            val spot = PostcardCatalogue.spot(place.id)!!
            assertTrue(place.id, place.height > 3f && place.height < 700f)
            assertTrue(place.id, place.width > 3f)
            val at = RealLineDepotEngine.Geo(place.latitude, place.longitude)
            assertEquals("${place.id} stands in its stamp's city", spot.stampID, RailPassportStationMapper.stampID(at, spot.region))
        }
        assertEquals(508f, RailPassportLandmarks.place("taipei-101")!!.height, 15f)
        assertNull(RailPassportLandmarks.place("nowhere"))
    }

    /** Every number of the table, to its last bit, as iOS's own code gave them. */
    @Test
    fun theLandmarksAreIosOwn() {
        fun hex(value: Float) = value.toRawBits().toUInt().toString(16)
        fun hex(value: Double) = value.toRawBits().toULong().toString(16)
        val lines = RailPassportLandmarks.places.map {
            "${it.id}|${hex(it.latitude)}|${hex(it.longitude)}|${hex(it.height)}|${hex(it.width)}|${hex(it.east)}|${hex(it.north)}|${hex(it.baseHeight)}|${hex(it.sink)}"
        }
        assertEquals("530f03ff4bd8f20f", PhotoPassportQuestions.fnv1a64(lines.joinToString("\n")))
    }

    @Test
    fun aMapHasTheLandmarksThatStandOnIt() {
        val at = RailPassportLandmarks.place("taipei-101")!!
        val anchor = GeoAnchor.create((at.latitude * 1e7).toLong(), (at.longitude * 1e7).toLong())!!
        val bounds = CatalogWorldBounds(4_194_304, 4_194_304)
        val frame = RealTrainMotionEngine.WorldFrame(anchor, bounds.width / 2.0, bounds.height / 2.0)
        val origin = frame.worldPosition(at.latitude, at.longitude)
        val found = RailPassportLandmarks.landmarks(frame, bounds, Map3DFollowEngine.Space(origin.x, origin.y)) { _, _ -> 7f }
        val foot = found.first { it.id == "taipei-101" }.foot
        assertEquals(0f, foot.x, 0.1f)
        assertEquals(7f, foot.y, 0f)
        assertEquals(0f, foot.z, 0.1f)
        assertTrue(found.any { it.id == "tw-landmark-taipei-dome" })
        assertFalse(found.any { it.id == "fukuoka-tower" })
    }

    // The picture

    /** Each of them can be taken: with the lens it recommends, from where that lens frames it, in a picture held either way. */
    @Test
    fun everyPostcardCanBeTaken() {
        for (place in RailPassportLandmarks.places) {
            val spot = PostcardCatalogue.spot(place.id)!!
            val landmark = landmark(place)
            for (viewport in listOf(Viewport(1_200f, 800f), Viewport(390f, 844f))) {
                val away = minOf(Sight.distanceFor(spot.recommendedLens, landmark, viewport.width / viewport.height), 3_900f)
                for (turn in listOf(0.0, 1.1, 2.9, 4.4)) {
                    val eye = Point(away * StrictMath.sin(turn).toFloat(), 30f, away * StrictMath.cos(turn).toFloat())
                    val capture = Evaluator.evaluateCapture(
                        camera(eye, landmark.middle, spot.recommendedLens, viewport), Sight.Place.FREE, Surroundings(listOf(landmark)), none,
                    )
                    assertEquals("${place.id} from $away m", listOf(spot), capture.postcards)
                    assertEquals(listOf(RailPassportEvent.PostcardTaken(place.id)), capture.events)
                }
            }
        }
    }

    @Test
    fun theSkyTheGroundAndTheOtherWayAreNoPostcards() {
        assertTrue(isTaken(facing))
        // Facing it, but up at the sky and down at the street.
        for ((y, wanted) in listOf(700f to Step.TiltDown, 3_000f to Step.TiltDown, -400f to Step.TiltUp, -3_000f to Step.TiltUp)) {
            val view = camera(south, Point(0f, y, 0f))
            assertFalse("$y", isTaken(view))
            assertEquals("$y", wanted, step(view))
        }
        for ((x, side) in listOf(810f to Sight.Side.LEFT, -810f to Sight.Side.RIGHT)) {
            val view = camera(south, Point(x, 117f, 0f))
            assertFalse(isTaken(view))
            assertEquals(Step.Turn(side, 45), step(view))
        }
        val back = camera(south, Point(1f, 20f, 2_000f))
        assertFalse(isTaken(back))
        assertEquals(180, (step(back) as Step.Turn).degrees)
        // Straight down on its roof.
        val over = camera(Point(0f, 1_500f, 40f), tower.middle)
        assertFalse(isTaken(over))
        assertEquals(Step.LookFromLower, step(over))
    }

    @Test
    fun fromRightBesideItTheCameraNeedOnlyFaceIt() {
        // A tall tower from the platforms at its foot: its middle is over the picture.
        val harukas = Sight.Landmark.of("kansai-abeno-harukas", Point.ZERO, 300f, 80f)
        fun verdict(target: Point) = Evaluator.verdict(
            harukas, camera(Point(0f, 12f, 100f), target, PhotoLensPreset.ULTRA_WIDE), Sight.Place.TRACK, Surroundings(listOf(harukas)),
        )
        assertEquals(PostcardVerdict.Accepted, verdict(Point(0f, 14f, 0f)))
        assertEquals("the platform's edge", PostcardVerdict.NotInPicture, verdict(Point(0f, -90f, 60f)))
        assertEquals(PostcardVerdict.NotInPicture, verdict(Point(100f, 14f, 200f)))
    }

    @Test
    fun theShareIsThePicturesOwn() {
        fun from(away: Float) = camera(Point(0f, 117f, away), tower.middle)
        // 50 mm sees 24 / 50 of the distance.
        assertEquals(234f / (810f * 0.48f), Evaluator.framing(tower, from(810f)).share, 0.01f)
        assertEquals(Step.TooSmall, step(from(3_000f)))
        assertEquals(Step.CutOff, step(from(400f)))
        assertEquals(Step.TooFar(300), step(from(4_260f)))
        assertEquals(Step.Underground, step(facing, Sight.Place.UNDERGROUND_TRACK))
        assertNull("too far to speak of", step(from(6_100f)))
    }

    // What stands in the way

    private val slab = Sight.Occluder.of("slab", Point(-20f, 0f, 390f), Point(30f, 200f, 410f))

    @Test
    fun aBuildingInTheWayAndTheWayRound() {
        assertFalse(isTaken(facing, listOf(slab)))
        assertEquals(Step.Blocked(Sight.Side.LEFT, 5), step(facing, boxes = listOf(slab)))
        assertEquals("a train cannot go round", Step.Blocked(null, 0), step(facing, Sight.Place.TRACK, listOf(slab)))
        // From where it says to go, the picture counts.
        val hidden = Evaluator.verdict(tower, facing, Sight.Place.FREE, Surroundings(listOf(tower)) { _, _ -> listOf(slab) }) as PostcardVerdict.Hidden
        assertTrue(isTaken(camera(hidden.obstruction.sidestep!!.eye, tower.middle), listOf(slab)))
    }

    /** A second building, found only from beside the first, sends the way round the other side. */
    @Test
    fun theWayRoundIsLookedAlongToo() {
        val second = Sight.Occluder.of("second", Point(-300f, 0f, 380f), Point(-21f, 200f, 410f))
        val around = Surroundings(listOf(tower)) { eye, _ -> if (eye.x < -5f) listOf(slab, second) else listOf(slab) }
        val hidden = Evaluator.verdict(tower, facing, Sight.Place.FREE, around) as PostcardVerdict.Hidden
        assertEquals(Sight.Side.RIGHT, hidden.obstruction.sidestep?.side)
        // Walls all round: no way.
        val walls = Surroundings(listOf(tower)) { eye, _ ->
            val (x, z) = eye.x * 0.8f to eye.z * 0.8f
            listOf(Sight.Occluder.of("${eye.x}", Point(x - 40f, 0f, z - 40f), Point(x + 40f, 300f, z + 40f)))
        }
        assertNull((Evaluator.verdict(tower, facing, Sight.Place.FREE, walls) as PostcardVerdict.Hidden).obstruction.sidestep)
    }

    /** From the air Taipei 101 shows from all eight sides: neither its own outline nor the lower city round it hides it. */
    @Test
    fun taipei101IsNotHiddenByItsOwnOutline() {
        val place = RailPassportLandmarks.place("taipei-101")!!
        val landmark = landmark(place)
        val spot = PostcardCatalogue.spot(place.id)!!
        fun square(x: Float, z: Float, half: Float) = listOf(Corner(x, z - half), Corner(x + half, z), Corner(x, z + half), Corner(x - half, z))
        val own = Roof(square(0f, 0f, 90f), place.height)
        val eyes = List(8) { i ->
            val turn = i * Math.PI / 4
            Triple(StrictMath.sin(turn).toFloat(), StrictMath.cos(turn).toFloat(), Unit).let { (x, z) -> Point(1_800f * x, 400f, 1_800f * z) }
        }
        val city = eyes.map { Roof(square(it.x / 6f, it.z / 6f, 40f), 90f) }
        fun steps(roofs: List<Roof>, eyes: List<Point>) = eyes.map { eye ->
            val around = Surroundings(listOf(landmark)) { from, to -> RailPassportOccluders.between(from, to, roofs, emptyList()) { _, _ -> 0f } }
            Evaluator.nearestGuidance(camera(eye, landmark.middle, spot.recommendedLens), Sight.Place.FREE, around, none)?.step
        }
        assertEquals(List(8) { Step.Ready }, steps(city + own, eyes))
        // As tall a neighbour in the middle of the line does.
        val neighbours = eyes.map { Roof(square(it.x / 2f, it.z / 2f, 60f), place.height) }
        assertTrue(steps(neighbours + own, eyes).all { it is Step.Blocked })
    }

    @Test
    fun whatIsReadAlongTheLineOfSight() {
        val flat = Ground { _, _ -> 0f }
        fun ring(x: Float, z: Float) = listOf(Corner(x - 20f, z - 20f), Corner(x + 20f, z - 20f), Corner(x + 20f, z + 20f), Corner(x - 20f, z + 20f))
        val roofs = listOf(Roof(ring(0f, 400f), 200f), Roof(ring(200f, 400f), 200f), Roof(ring(0f, 805f), 200f), Roof(ring(0f, 0f), 234f))
        val far = Sight.Occluder.of("far", Point(300f, 0f, 400f), Point(320f, 50f, 420f))
        assertEquals(
            "neither the one beside the line, the one at the camera nor the landmark's own", listOf("building-0"),
            RailPassportOccluders.between(south, tower, roofs, listOf(far), flat).map { it.id },
        )
        assertEquals(listOf("slab"), RailPassportOccluders.between(south, tower, emptyList(), listOf(slab, far), flat).map { it.id })
        val ridge = Ground { _, z -> if (abs(z - 400f) < 80f) 150f else 0f }
        assertEquals(listOf("ground"), RailPassportOccluders.between(south, tower, emptyList(), emptyList(), ridge).map { it.id })
    }

    @Test
    fun aBuildingTurnedAcrossTheMapLeavesItsCornersOpen() {
        // A square of 60 m standing on its corner.
        val boxes = RailPassportOccluders.boxes(listOf(Corner(0f, -30f), Corner(30f, 0f), Corner(0f, 30f), Corner(-30f, 0f)), 25f, "turned")
        assertTrue(boxes.size > 5)
        assertTrue(boxes.any { it.minimum.x <= -25f && it.maximum.x >= 25f })
        assertFalse("a corner of the square round it", boxes.any { it.minimum.x <= 22f && it.maximum.x >= 22f && it.minimum.z <= 22f && it.maximum.z >= 22f })
        assertTrue(boxes.all { it.maximum.y == 25f })
        val straight = listOf(Corner(0f, 0f), Corner(60f, 0f), Corner(60f, 40f), Corner(0f, 40f))
        assertEquals(1, RailPassportOccluders.boxes(straight, 25f, "straight").size)
        assertEquals(0, RailPassportOccluders.boxes(straight.take(2), 25f, "no building").size)
    }

    @Test
    fun aHillInTheWay() {
        assertNull(RailPassportOccluders.hill(south, tower) { _, _ -> 0f })
        val hill = RailPassportOccluders.hill(south, tower) { _, z -> if (abs(z - 400f) < 80f) 150f else 0f }
        assertNotNull(hill)
        assertFalse(isTaken(facing, listOf(hill!!)))
        assertNull("the landmark's own hill", RailPassportOccluders.hill(south, tower) { _, z -> if (z < 21f) 150f else 0f })
        // What is at the camera and what the landmark stands on hide nothing.
        assertTrue(RailPassportOccluders.isPassedOver(Sight.Occluder.of("a", Point(5f, 0f, 800f), Point(30f, 90f, 830f)), south, tower))
        assertTrue(RailPassportOccluders.isPassedOver(Sight.Occluder.of("b", Point(-5f, 0f, -5f), Point(30f, 90f, 30f)), south, tower))
        assertFalse(RailPassportOccluders.isPassedOver(slab, south, tower))
    }

    // Which one, and the shutter

    @Test
    fun whichPostcardIsSpokenOf() {
        fun landmark(id: String, x: Float, z: Float) = Sight.Landmark.of(id, Point(x, 0f, z), 234f, 44f)
        val around = Surroundings(listOf(landmark("fukuoka-tower", 900f, 810f), landmark("taipei-101", 0f, -400f), landmark("jp-station-kyoto", 0f, 5_500f)))
        val ahead = camera(south, Point(0f, 117f, -400f))
        fun spoken(view: Camera, vararg held: String) =
            Evaluator.nearestGuidance(view, Sight.Place.FREE, around, RailPassportProgress.of(postcards = held.toSet()))!!
        assertEquals("the one in the picture", "taipei-101", spoken(ahead).spot.id)
        assertEquals(Step.Ready, spoken(ahead).step)
        assertFalse(spoken(ahead).isCollected)
        assertTrue("still the one in the picture", spoken(ahead, "taipei-101").isCollected)
        val away = camera(south, Point(-900f, 117f, 810f))
        assertEquals("none in it: the nearest", "fukuoka-tower", spoken(away).spot.id)
        assertEquals("the nearest not collected", "taipei-101", spoken(away, "fukuoka-tower").spot.id)
        assertNull(Evaluator.nearestGuidance(ahead, Sight.Place.FREE, Surroundings(emptyList()), none))
    }

    @Test
    fun aPictureOfTwoIsTwoPostcardsOnceAndUnlocksTheCity() {
        val left = Sight.Landmark.of("fukuoka-tower", Point(-90f, 0f, 0f), 234f, 44f)
        val right = Sight.Landmark.of("jp-castles-kokura", Point(90f, 0f, 0f), 200f, 44f)
        val around = Surroundings(listOf(right, left))
        val stops = RailPassportProgress.of(mapOf("jp-kyushu:city:fukuoka" to setOf("博多", "天神", "小倉")))
        val first = Evaluator.evaluateCapture(facing, Sight.Place.FREE, around, stops)
        assertEquals(listOf("fukuoka-tower", "jp-castles-kokura"), first.postcards.map { it.id })
        assertEquals(
            listOf(
                RailPassportEvent.PostcardTaken("fukuoka-tower"), RailPassportEvent.PostcardTaken("jp-castles-kokura"),
                RailPassportEvent.StampUnlocked("jp-kyushu:city:fukuoka"),
            ),
            first.events,
        )
        assertEquals(stops.stations, first.progress.stations)
        val again = Evaluator.evaluateCapture(facing, Sight.Place.FREE, around, first.progress)
        assertEquals("celebrated once", Evaluator.Capture(first.postcards, first.progress, emptyList()), again)
        assertEquals("no postcard of that name", stops, stops.recording("nowhere"))
    }

    // Held to iOS

    private class Random {
        private var state = 2_323uL

        fun next(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toInt()
        }

        fun span(low: Int, high: Int): Float = (low + next(high - low + 1)).toFloat()
    }

    private fun text(step: Step?): String {
        fun name(side: Sight.Side?) = side?.name?.lowercase() ?: "-"
        return when (step) {
            null -> "none"
            Step.Ready -> "ready"
            Step.Underground -> "underground"
            is Step.TooFar -> "far ${step.metres}"
            Step.TooSmall -> "small"
            Step.CutOff -> "cut"
            is Step.Turn -> "turn ${name(step.side)} ${step.degrees}"
            Step.TiltUp -> "up"
            Step.TiltDown -> "down"
            Step.LookFromLower -> "lower"
            is Step.Blocked -> "blocked ${name(step.side)} ${step.degrees}"
        }
    }

    /** A random camera's answer: the next step, how many postcards its picture is, and how the landmark lies in it. */
    private fun answer(r: Random): String {
        val place = RailPassportLandmarks.places[r.next(49)]
        val landmark = landmark(place, Point(0f, r.span(0, 60), 0f))
        val reach = listOf(300, 1_200, 5_000)[r.next(3)]
        val eye = Point(r.span(-reach, reach), r.span(2, 40) * (if (r.next(3) == 0) 20f else 2f), r.span(-reach, reach) + 0.5f)
        val off = if (r.next(3) == 0) 400f else 20f
        val target = Point(r.span(-10, 10) / 10f * off, landmark.middle.y + r.span(-10, 10) / 10f * off, r.span(-10, 10) / 10f * off)
        val viewport = listOf(Viewport(1_200f, 800f), Viewport(390f, 844f), Viewport(844f, 390f))[r.next(3)]
        val lens = PhotoLensPreset.entries[r.next(PhotoLensPreset.entries.size)]
        val from = listOf(Sight.Place.FREE, Sight.Place.FREE, Sight.Place.FREE, Sight.Place.TRACK, Sight.Place.UNDERGROUND_TRACK)[r.next(5)]
        val boxes = List(r.next(4)) { i ->
            val share = r.span(2, 8) / 10f
            val x = eye.x * share + r.span(-60, 60)
            val z = eye.z * share + r.span(-60, 60)
            Sight.Occluder.of("b$i", Point(x, 0f, z), Point(x + r.span(5, 80), r.span(5, 300), z + r.span(5, 80)))
        }
        val view = camera(eye, target, lens, viewport)
        val around = Surroundings(listOf(landmark)) { _, _ -> boxes }
        val framing = Evaluator.framing(landmark, view)
        val taken = Evaluator.evaluateCapture(view, from, around, none).postcards.size
        return "${text(Evaluator.nearestGuidance(view, from, around, none)?.step)}|$taken|${framing.isInPicture}|${framing.share.toRawBits().toUInt().toString(16)}"
    }

    /**
     * [PhotoPassportQuestions]' way: random cameras, and what iOS's own code answered to the question
     * of that number. The step and the verdict are the same; the share of the picture as near as the
     * two platforms' sines may differ.
     */
    @Test
    fun randomCamerasAnswerAsIosDoes() {
        val rows = answers.trim().lines().map { it.trim() }.associate { it.substringBefore(' ').toInt() to it.substringAfter(' ') }
        val random = Random()
        val ours = List(rows.keys.max() + 1) { answer(random) }
        assertEquals(144, rows.size)
        for ((number, theirs) in rows) {
            assertEquals("$number", theirs.substringBeforeLast('|'), ours[number].substringBeforeLast('|'))
            fun share(row: String) = Float.fromBits(row.substringAfterLast('|').toUInt(16).toInt())
            assertEquals("$number", share(theirs), share(ours[number]), maxOf(1e-4f, share(theirs) * 1e-4f))
        }
    }

    /** The outlines cut into boxes and the first ground in the way are plain sums: the same as iOS's to the last bit. */
    @Test
    fun boxesAndHillsAreIosOwn() {
        fun text(box: Sight.Occluder) = listOf(box.minimum.x, box.minimum.y, box.minimum.z, box.maximum.x, box.maximum.y, box.maximum.z)
            .joinToString(",") { it.toRawBits().toUInt().toString(16) }
        val r = Random()
        val outlines = ArrayList<String>()
        val hills = ArrayList<String>()
        repeat(2_000) {
            val ring = List(r.next(8)) { Corner(r.span(-400, 400) / 4f, r.span(-400, 400) / 4f) }
            outlines += RailPassportOccluders.boxes(ring, r.span(3, 200), "x").joinToString(";", transform = ::text)
            val landmark = Sight.Landmark.of("x", Point(0f, r.span(0, 50), 0f), r.span(10, 300), r.span(10, 300))
            val eye = Point(r.span(-3_000, 3_000), r.span(20, 600), r.span(-3_000, 3_000))
            val ridge = r.span(-1_000, 1_000)
            val high = r.span(0, 400)
            val wide = r.span(50, 600)
            hills += RailPassportOccluders.hill(eye, landmark) { x, _ -> maxOf(0f, high - abs(x - ridge) * high / wide) }?.let(::text) ?: "none"
        }
        assertEquals("5b36e0c4698d7c17", PhotoPassportQuestions.fnv1a64(outlines.joinToString("\n")))
        assertEquals("d81456d125ec283d", PhotoPassportQuestions.fnv1a64(hills.joinToString("\n")))
    }

    private val answers = """
        0 underground|0|true|3d37294d
        1 turn left 165|0|false|4354213d
        2 small|0|true|3e26c702
        3 far 1700|0|true|3e8a0b80
        4 cut|0|true|405946cc
        5 underground|0|true|3ea217d2
        6 ready|1|true|3f0ea744
        7 blocked left 5|0|true|3ed39e31
        8 cut|0|true|3ffa5f96
        9 far 500|0|true|3d260a3d
        10 ready|1|true|3f65214f
        11 turn left 105|0|false|425d9bc1
        12 ready|1|true|3eb4c323
        13 ready|1|true|3eb99ec0
        14 underground|0|true|3e283069
        16 lower|0|false|3edbf9cd
        17 small|0|true|3c93c402
        18 cut|0|true|3ff4ec9d
        19 ready|1|true|3f3ae837
        20 small|0|true|3dc67b05
        21 cut|0|true|40fdf65a
        22 cut|0|true|3fc8946a
        23 cut|0|true|4097c7ea
        24 cut|0|true|3fbc70dd
        25 far 1300|0|true|3dd1fb71
        27 turn right 35|0|false|401a5213
        28 blocked - 0|0|true|3f2f4a84
        29 none|0|true|3e94f51b
        30 turn right 15|0|false|3e1cc973
        31 ready|1|true|3ed4fb89
        32 blocked left 5|0|true|3f341544
        33 small|0|true|3dfdfc0e
        34 ready|1|true|3e7275b1
        35 turn left 20|0|false|406a8a5a
        36 small|0|true|3e016157
        37 far 700|0|true|3e7c02b8
        38 far 500|0|true|3eb6c222
        40 turn right 5|0|false|3ef4a4f5
        41 far 1000|0|true|3c001f61
        42 ready|1|true|3e621dce
        43 far 200|0|true|3cf7efc4
        44 blocked - 0|0|true|3e8a38d6
        45 cut|0|true|406a3ee5
        47 blocked right 5|0|true|3e7643af
        48 turn right 115|0|false|41071fa8
        49 cut|0|true|4062469f
        50 turn right 25|0|false|3fef3524
        51 cut|0|true|3f99d1eb
        52 blocked right 5|0|true|3ef18ca3
        53 small|0|true|3dc2c50c
        54 blocked - 0|0|true|3f3531c7
        56 turn left 150|0|false|44d9e5e8
        57 cut|0|true|40ebb1d6
        58 far 500|0|true|3e3695c1
        59 small|0|true|3e139011
        60 far 600|0|true|3e3ac720
        61 small|0|true|3d7d6c61
        62 small|0|true|3d336a32
        63 cut|0|true|40928e91
        64 ready|1|true|3ee8e93a
        65 turn right 15|0|false|3ddde131
        66 far 900|0|true|3d19ec23
        68 turn right 50|0|false|41588a36
        70 turn right 145|0|false|425be4b2
        71 turn right 155|0|false|42ba02af
        72 small|0|true|3dea92cc
        73 far 600|0|true|3e6f087c
        74 none|0|true|3c807f18
        75 small|0|true|3e262de9
        76 blocked left 5|0|true|3f4b6830
        77 turn right 115|0|false|43314a5e
        78 ready|1|true|3edb1cb0
        79 far 900|0|true|3ccef85c
        80 ready|1|true|3ec94e8e
        82 small|0|true|3da3ae10
        84 ready|1|true|3f590601
        86 lower|0|false|3e1e2832
        91 blocked - 0|0|true|3efa5aa1
        97 turn right 130|0|false|4475dfa6
        102 lower|0|false|3e3ba53b
        105 none|0|true|3d35e1ed
        111 blocked left 10|0|true|3e7403cc
        113 blocked - 0|0|true|3f430baf
        117 turn right 55|0|false|411c8d0b
        127 up|0|false|3f2ca014
        136 up|0|false|3fc4da95
        140 turn left 5|0|false|4018d6a0
        157 none|0|true|3cab1625
        160 turn left 175|0|false|451a7dd7
        168 lower|0|false|3e959a7c
        175 lower|0|false|3f0ba7c4
        183 down|0|false|4070a5a3
        192 down|0|false|3e71fbaa
        198 up|0|false|40962977
        203 up|0|false|3f1ccaa4
        207 lower|0|false|3dbfd3bf
        210 turn left 15|0|false|3fa17329
        212 turn left 90|0|false|414c457b
        214 blocked right 5|0|true|3e4cce92
        218 blocked left 5|0|true|3f20efcb
        232 down|0|false|3eb0813f
        237 turn left 20|0|false|3f576756
        242 lower|0|false|3ecb6291
        243 turn left 75|0|false|421a4f2f
        244 turn left 20|0|false|3fbc31a3
        249 down|0|false|400179f3
        253 lower|0|false|3ee552e9
        256 turn left 50|0|false|406789c9
        266 lower|0|false|3ed21613
        270 blocked left 5|0|true|3e859682
        280 lower|0|false|4016c95f
        283 down|0|false|3e2efc86
        306 lower|0|false|40e20122
        319 lower|0|false|3edb6a76
        320 down|0|false|3f5670fd
        325 blocked left 5|0|true|3f3bb78c
        335 blocked right 5|0|true|3f017e6d
        338 up|0|false|4000885c
        341 blocked right 20|0|true|3f61968e
        359 down|0|false|40a5c03e
        370 blocked left 5|0|true|3f6c9171
        373 blocked right 5|0|true|3e9d7c49
        396 down|0|false|3e5be009
        426 blocked right 5|0|true|3ea6e732
        444 blocked right 25|0|true|3f36c325
        541 blocked left 15|0|true|3ef962bc
        556 down|0|false|3f9f5986
        560 blocked left 5|0|true|3edd19ab
        587 blocked right 5|0|true|3f0e1704
        614 down|0|false|408537a1
        631 blocked left 50|0|true|3e9aecf6
        645 blocked right 10|0|true|3eaff9cb
        692 blocked left 5|0|true|3ef0efb1
        713 down|0|false|404d4ff6
        721 up|0|false|3f78c385
        768 blocked right 5|0|true|3f212265
        775 blocked right 5|0|true|3e816329
        790 up|0|false|4072060c
        811 up|0|false|409e92a2
        821 up|0|false|3f952872
        903 up|0|false|3dca29e2
        905 down|0|false|3f5d6a0b
        987 up|0|false|400479b9
        1104 up|0|false|3e2fa987
    """
}

package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailPassportPhotoEvaluator.Step
import io.github.a91453.railwaygame.RailPassportStore.LoadStatus
import io.github.a91453.railwaygame.RailPassportStore.Notice
import io.github.a91453.railwaygame.RailPassportStore.SaveStatus
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.time.ZoneId
import kotlin.math.cos
import kotlin.math.sin
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight

/** Decision 2325: the drawn map as the postcards' rules read it, and a press of the shutter down to the passport's file. */
class PhotoPostcardsTest {
    @get:Rule val folder = TemporaryFolder()

    private companion object {
        const val TERRAIN = 84 * 84 * 4
        const val NORTH = "tw:city:north"
        val taipei = WorldRegionInfo("taiwan", false, true, 1_280_000, 1_280_000, 250_478_000, 1_215_170_000, 0, 0)
        val frame = SceneGeoFrame.of(taipei, emptyList())!!
        val tower = RailPassportLandmarks.place("taipei-101")!!
        val everything = PhotoLandmarks(drawn = setOf("taipei-101"), listed = setOf("taipei-101"))
        val none = RailPassportProgress.EMPTY
    }

    // The mesh

    /** A box as `addBox` lays it: the four corners of its top, then its sides. */
    private class Building(val x: Float, val z: Float, val halfX: Float, val halfZ: Float, val top: Float, val wall: Int = PhotoPostcards.FLOOR_WALL)

    private fun mesh(buildings: List<Building> = emptyList(), ground: Float = 12f, terrain: Boolean = true): Scene3DMeshData {
        val count = (if (terrain) TERRAIN else 0) + buildings.size * PhotoPostcards.BOX_VERTICES
        val out = ByteBuffer.allocateDirect(count * PhotoPostcards.VERTEX_BYTES).order(ByteOrder.nativeOrder())
        var at = 0
        fun add(x: Float, y: Float, z: Float, surface: Int) {
            // The meta's higher bytes hold other things and are not the surface.
            out.putFloat(at, x).putFloat(at + 4, y).putFloat(at + 8, z).putInt(at + PhotoPostcards.META_AT, surface or 0x51_00)
            at += PhotoPostcards.VERTEX_BYTES
        }
        if (terrain) for (row in 0 until 84) for (column in 0 until 84) {
            for ((c, r) in listOf(0 to 0, 0 to 1, 1 to 1, 1 to 0)) add(-5_040f + (column + c) * 120f, ground, -5_040f + (row + r) * 120f, 0)
        }
        for (b in buildings) {
            val corners = listOf(b.x - b.halfX to b.z - b.halfZ, b.x - b.halfX to b.z + b.halfZ, b.x + b.halfX to b.z + b.halfZ, b.x + b.halfX to b.z - b.halfZ)
            for ((x, z) in corners) add(x, b.top, z, PhotoPostcards.CONCRETE)
            for (side in 0 until 4) {
                val (from, to) = corners[side] to corners[(side + 1) % 4]
                add(from.first, ground, from.second, b.wall)
                add(to.first, ground, to.second, b.wall)
                add(to.first, b.top, to.second, b.wall)
                add(from.first, b.top, from.second, b.wall)
            }
        }
        return Scene3DMeshData(count, 0, out, ByteBuffer.allocateDirect(0), 0f, 0f, 0)
    }

    private fun postcards(mesh: Scene3DMeshData?) = PhotoPostcards.of(taipei, frame, mesh)!!

    @Test
    fun theLandmarksStandWhereTheMapPutsThem_onItsGround() {
        val foot = postcards(mesh()).landmarks.first { it.id == "taipei-101" }.foot
        assertEquals(frame.sceneX(tower.longitude) + tower.east, foot.x.toDouble(), 0.5)
        assertEquals(frame.sceneZ(tower.latitude) - tower.north, foot.z.toDouble(), 0.5)
        assertEquals(12f, foot.y, 0.01f)
        // A scene laid from a station keeps the landmark at the same place on the Earth.
        val station = StationPlace("松山", 121.578, 25.0493, false, sceneX = 1_000f, sceneY = 0f, sceneZ = -2_000f, index = 3)
        val shifted = SceneGeoFrame.of(taipei, listOf(station))!!
        run {
            val moved = PhotoPostcards.of(taipei, shifted, null)!!.landmarks.first { it.id == "taipei-101" }.foot
            assertEquals(shifted.sceneX(tower.longitude) + tower.east, moved.x.toDouble(), 0.5)
            assertEquals(shifted.sceneZ(tower.latitude) - tower.north, moved.z.toDouble(), 0.5)
        }
        assertFalse("another land's is not here", postcards(null).landmarks.any { it.id == "fukuoka-tower" })
    }

    @Test
    fun aMapWithNoPlaceOnTheEarthHasNoPostcards() {
        assertNull(PhotoPostcards.of(null, frame, null))
        assertNull(PhotoPostcards.of(taipei, null, mesh()))
        val nowhere = WorldRegionInfo("x", false, true, 0, 0, 250_478_000, 1_215_170_000, 0, 0)
        assertEquals(emptyList<Sight.Landmark>(), PhotoPostcards.of(nowhere, frame, null)!!.landmarks)
    }

    @Test
    fun theGroundIsANumberEverywhere() {
        val mesh = mesh(ground = 40f)
        val ground = PhotoPostcards.ground(TerrainHeights3D.of(mesh.vertices, mesh.vertexCount))
        assertEquals(40f, ground.height(100f, -200f), 0.01f)
        assertEquals("outside the built land", 6f, ground.height(50_000f, 0f), 0f)
        assertEquals("nothing built yet", 6f, PhotoPostcards.ground(null).height(0f, 0f), 0f)
    }

    @Test
    fun everyBuildingIsReadByItsRoof_andNothingElseIs() {
        val buildings = listOf(
            Building(100f, 200f, 20f, 10f, 60f),
            Building(-300f, 50f, 15f, 15f, 90f, PhotoPostcards.CURTAIN_WALL),
            Building(0f, 0f, 5f, 5f, 30f, wall = PhotoPostcards.CONCRETE),
        )
        val mesh = mesh(buildings)
        val roofs = PhotoPostcards.roofs(mesh.vertices, mesh.vertexCount)
        assertEquals("a concrete box with no urban wall is no building", listOf(60f, 90f), roofs.map { it.top })
        assertEquals(listOf(80f, 120f), roofs[0].ring.map { it.x }.let { listOf(it.min(), it.max()) })
        assertEquals(listOf(190f, 210f), roofs[0].ring.map { it.z }.let { listOf(it.min(), it.max()) })
        assertEquals("the mesh itself is left as it was", 0, mesh.vertices.position())
        // One cut short, or that says more than it has.
        assertEquals(1, PhotoPostcards.roofs(mesh.vertices, TERRAIN + 39).size)
        assertEquals(2, PhotoPostcards.roofs(mesh.vertices, Int.MAX_VALUE).size)
        assertEquals(0, PhotoPostcards.roofs(ByteBuffer.allocateDirect(0), 0).size)
    }

    /** The codes it reads are GameCoreC's. */
    @Test
    fun theSurfacesAreGameCoresOwn() {
        val scene = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/Scene3D.swift").readText()
        for ((name, code) in listOf("urbanFloorWall" to PhotoPostcards.FLOOR_WALL, "urbanCurtainWall" to PhotoPostcards.CURTAIN_WALL, "concrete" to PhotoPostcards.CONCRETE)) {
            assertTrue("$name is $code", scene.contains("case $name = $code\n"))
        }
    }

    // The camera

    /** An eye [away] metres from the landmark's middle, [turn] radians round it from the south. */
    private fun sight(landmark: Sight.Landmark, away: Float, turn: Double = 0.0, lens: PhotoLensPreset = PhotoLensPreset.STREET, rise: Double = 40.0): PhotoSight {
        val middle = landmark.middle
        val eye = SpeedSense3D.Eye(
            middle.x + away * sin(turn), landmark.foot.y + rise, middle.z + away * cos(turn),
            middle.x.toDouble(), middle.y.toDouble(), middle.z.toDouble(),
        )
        return PhotoSight(PhotoPostcards.camera(eye, PhotoMode.lensDegrees(lens), 1_080, 2_160)!!, Sight.Place.FREE)
    }

    @Test
    fun theRulesReadTheSameEyeThePictureWasDrawnFrom() {
        for (turn in listOf(0.0, 0.7, 2.0, 3.1, 5.5)) for (rise in listOf(-300.0, 0.0, 200.0, 4_000.0)) {
            val eye = SpeedSense3D.Eye(700 * sin(turn), 20 + rise, 700 * cos(turn), 0.0, 20.0, 0.0)
            val camera = PhotoPostcards.camera(eye, 27.0, 1_000, 500)!!
            assertEquals(eye.x, camera.eye.x.toDouble(), 0.1)
            assertEquals(eye.y, camera.eye.y.toDouble(), 0.1)
            assertEquals(eye.z, camera.eye.z.toDouble(), 0.1)
            assertEquals(Math.toRadians(27.0).toFloat(), camera.lens!!, 1e-6f)
            assertEquals(2f, camera.viewport.width / camera.viewport.height, 0f)
        }
        assertNull("it looks nowhere", PhotoPostcards.camera(SpeedSense3D.Eye(1.0, 2.0, 3.0, 1.0, 2.0, 3.0), 45.0, 10, 10))
        val eye = SpeedSense3D.Eye(1.0, 2.0, 3.0, 0.0, 0.0, 0.0)
        for (lens in listOf(0.0, -3.0, Double.NaN)) assertNull(PhotoPostcards.camera(eye, lens, 10, 10))
        assertNull(PhotoPostcards.camera(SpeedSense3D.Eye(Double.NaN, 2.0, 3.0, 0.0, 0.0, 0.0), 45.0, 10, 10))
    }

    private fun framed(postcards: PhotoPostcards): PhotoSight {
        val landmark = postcards.landmarks.first { it.id == "taipei-101" }
        return sight(landmark, Sight.distanceFor(PhotoLensPreset.STREET, landmark, 0.5f))
    }

    @Test
    fun aLandmarkWellInTheFrameIsAPostcard_andAWallBeforeItHidesIt() {
        val open = postcards(mesh())
        val sight = framed(open)
        val guidance = open.guidance(sight, everything, none)!!
        assertEquals("taipei-101", guidance.spot.id)
        assertEquals(Step.Ready, guidance.step)
        assertFalse(guidance.isCollected)
        assertEquals(listOf("taipei-101"), open.capture(sight, everything, none).postcards.map { it.id })
        // The same from the same place, with a wide tall building half way.
        val landmark = open.landmarks.first { it.id == "taipei-101" }
        val eye = sight.camera.eye
        val wall = Building((landmark.foot.x + eye.x) / 2, (landmark.foot.z + eye.z) / 2, 400f, 20f, 900f)
        val hidden = postcards(mesh(listOf(wall)))
        assertTrue(hidden.guidance(sight, everything, none)!!.step is Step.Blocked)
        assertEquals(emptyList<String>(), hidden.capture(sight, everything, none).postcards.map { it.id })
    }

    @Test
    fun theGuideFollowsTheCamera() {
        val map = postcards(mesh())
        val landmark = map.landmarks.first { it.id == "taipei-101" }
        val ready = framed(map)
        fun step(camera: Map3DFollowEngine.Camera) = map.guidance(PhotoSight(camera, Sight.Place.FREE), everything, none)?.step
        // From the same place due south, looking half to the west and half to the east of it.
        val eye = ready.camera.eye
        fun looking(east: Double) = PhotoPostcards.camera(
            SpeedSense3D.Eye(eye.x.toDouble(), eye.y.toDouble(), eye.z.toDouble(), eye.x + east, eye.y.toDouble(), eye.z - 500.0),
            PhotoMode.lensDegrees(PhotoLensPreset.STREET), 1_080, 2_160,
        )!!
        assertEquals(Sight.Side.RIGHT, (step(looking(-500.0)) as Step.Turn).side)
        assertEquals(Sight.Side.LEFT, (step(looking(500.0)) as Step.Turn).side)
        assertEquals(Step.TooSmall, step(sight(landmark, 3_800f, lens = PhotoLensPreset.ULTRA_WIDE).camera))
        val kept = none.recording("taipei-101")
        assertTrue(map.guidance(ready, everything, kept)!!.isCollected)
    }

    @Test
    fun onlyWhatStandsInThePictureCounts() {
        val map = postcards(mesh())
        val sight = framed(map)
        assertEquals("nothing is drawn there", 0, map.capture(sight, PhotoLandmarks.NONE, none).postcards.size)
        assertNull(map.guidance(sight, PhotoLandmarks.NONE, none))
        // Listed, but not drawn: near, there is nothing to see; far off it is drawn on the way.
        val listed = PhotoLandmarks(emptySet(), setOf("taipei-101"))
        assertEquals(0, map.capture(sight, listed, none).postcards.size)
        assertNull(map.guidance(sight, listed, none))
        assertFalse(listed.mayGuide("taipei-101", 4_000f))
        assertTrue(listed.mayGuide("taipei-101", 4_000.5f))
        assertFalse(listed.mayGuide("fukuoka-tower", 9_000f))
        assertTrue(everything.mayGuide("taipei-101", 1f))
        val landmark = map.landmarks.first { it.id == "taipei-101" }
        assertTrue(map.guidance(sight(landmark, 6_000f), listed, none)!!.step is Step.TooFar)
    }

    @Test
    fun theScenesNamesAreThePostcards() {
        val names = PhotoLandmarks.of(listOf("taipei101"), listOf("kaohsiung85SkyTower", "fukuoka-tower"))
        assertEquals(setOf("taipei-101"), names.drawn)
        assertEquals(setOf("taipei-101", "kaohsiung-85-sky-tower", "fukuoka-tower"), names.listed)
        val postcards = PostcardCatalogue.spots.map { it.id }
        assertTrue(postcards.containsAll(names.listed))
    }

    // The shutter

    private val file get() = File(folder.root, RailPassportStore.FILE_NAME)
    private fun desk(store: RailPassportStore? = RailPassportStore(file)) = PassportDesk(null, store) { 1_000 }

    /** The shutter as the photo mode makes it, over a map with the tower in its frame. */
    private fun press(desk: PassportDesk, saves: Boolean = true, photograph: Boolean = true, order: MutableList<String> = ArrayList()): PhotoOutcome {
        val map = postcards(null)
        val sight = framed(map)
        return runBlocking {
            PhotoShutter<String>(
                take = { order += "take"; if (photograph) PhotoPicture("picture", sight) else null },
                postcards = { at -> map.capture(at, everything, desk.state.value.rail?.progress ?: none).postcards.map { it.id } },
                keep = { ids -> order += "keep"; desk.keepPostcards(ids) },
                save = { picture -> order += "save $picture"; saves },
            ).press()
        }
    }

    @Test
    fun aPictureOfALandmarkIsWrittenIntoThePassport_andToldOnce() {
        val desk = desk()
        assertTrue(desk.keepsPostcards)
        val order = ArrayList<String>()
        val first = press(desk, order = order)
        assertEquals(listOf("take", "keep", "save picture"), order)
        assertTrue(first.isSaved)
        val firstKept = checkNotNull(first.kept)
        assertEquals(SaveStatus.Written, firstKept.status)
        assertEquals(listOf(RailPassportEvent.PostcardTaken("taipei-101")), firstKept.events)
        assertEquals("it is in the file already", setOf("taipei-101"), RailPassportStore(file).load().progress.postcards)
        val written = file.readBytes()
        assertTrue(file.setLastModified(1_000_000))
        val again = press(desk)
        val againKept = checkNotNull(again.kept)
        assertEquals(SaveStatus.Unchanged, againKept.status)
        assertEquals(emptyList<RailPassportEvent>(), againKept.events)
        assertEquals(1_000_000, file.lastModified())
        assertTrue(written.contentEquals(file.readBytes()))
        // Another game on the same phone, too.
        assertEquals(emptyList<RailPassportEvent>(), press(desk()).kept!!.events)
    }

    @Test
    fun thePictureAndThePassportDoNotWaitOnEachOther() {
        val desk = desk()
        val unsaved = press(desk, saves = false)
        assertFalse(unsaved.isSaved)
        assertEquals(setOf("taipei-101"), RailPassportStore(file).load().progress.postcards)
        assertEquals(listOf(RailPassportEvent.PostcardTaken("taipei-101")), unsaved.kept!!.events)
        val demo = press(desk(null))
        assertEquals("a look at the bundled game keeps none", PhotoOutcome(isSaved = true, kept = null), demo)
        assertEquals(PhotoOutcome(isSaved = false, kept = null), press(desk, photograph = false))
        // A picture whose camera is not known is a picture all the same.
        val blind = runBlocking {
            PhotoShutter<String>({ PhotoPicture("p", null) }, { error("no camera") }, { error("no postcard") }, { true }).press()
        }
        assertEquals(PhotoOutcome(isSaved = true, kept = null), blind)
    }

    @Test
    fun aPostcardMakesTheStampThatWaitedForIt_andTheRegionAndThePassport() {
        val store = RailPassportStore(file)
        store.save(RailPassportProgress.of(mapOf(NORTH to setOf("台北", "松山", "南港"))))
        val desk = desk()
        val kept = desk.keepPostcards(listOf("taipei-101"))!!
        assertEquals(listOf(RailPassportEvent.PostcardTaken("taipei-101"), RailPassportEvent.StampUnlocked(NORTH)), kept.events)
        val rail = desk.state.value.rail!!
        assertEquals("the passport's page tells of the stamp", listOf(RailPassportEvent.StampUnlocked(NORTH)), rail.events)
        assertEquals(kept.progress, rail.progress)
        assertNull(rail.notice)
        assertEquals(3, rail.progress.stations[NORTH]!!.size)
        // An ordinary postcard after it leaves the milestone up.
        desk.keepPostcards(listOf("fukuoka-tower"))
        assertEquals(listOf(RailPassportEvent.StampUnlocked(NORTH)), desk.state.value.rail!!.events)

        // Everything but one postcard: the last picture finishes its stamp, its region and the passport.
        val all = RailPassportStampCatalogue.stamps.associate { stamp -> stamp.id to (1..40).map { "s$it" }.toSet() }
        val postcards = PostcardCatalogue.spots.map { it.id }.toSet()
        // The only postcard of a stamp that asks for one.
        val last = PostcardCatalogue.spots.first { spot ->
            val stamp = RailPassportStampCatalogue.stamps.first { it.id == spot.stampID }
            PostcardCatalogue.spots(stamp.id).size == stamp.requiredPostcards
        }
        assertTrue(file.delete())
        store.save(RailPassportProgress.of(all, postcards - last.id))
        val end = desk().keepPostcards(listOf(last.id))!!.events
        assertEquals(RailPassportEvent.PostcardTaken(last.id), end.first())
        assertTrue("$end", end.any { it is RailPassportEvent.StampUnlocked } && end.any { it is RailPassportEvent.RegionCompleted })
        assertTrue("$end", RailPassportEvent.PassportCompleted in end)
        for (language in AdvisorLanguage.entries) {
            val mode = PhotoMode().apply { open(FlatMap) }
            assertTrue(mode.beginTaking())
            mode.taken(true, RailPassportStore.SaveResult(none, SaveStatus.Written, end), language)
            // The postcard, and the rarest thing it finished.
            val whole = RailPassportPresenter.text(RailPassportEvent.PassportCompleted, language)
            val lines = mode.notice!!.text!!.lines()
            assertEquals(2, lines.size)
            assertEquals(RailPassportPresenter.text(RailPassportEvent.PostcardTaken(last.id), language), lines[0])
            assertEquals(whole, lines[1])
        }
    }

    private object FlatMap : PhotoMapPort {
        override fun stand() = PhotoStand(PhotoCamera3D(0.0, 0.0, 0.0, 0.0, 500.0), 40.0, 45.0, Map3DFollowEngine.Viewport(100f, 200f)) { _, _ -> 0f }
        override fun show(camera: PhotoCamera3D) = Unit
        override fun light(light: PhotoLightingOverride, exposure: PhotoExposureBias) = Unit
        override fun leaveTrain() = Unit
        override fun end() = Unit
        override fun sight(): PhotoSight? = null
    }

    @Test
    fun aPassportThatCannotBeWrittenIsLeftAsItIs_andToldOf() {
        val newer = """{"schemaVersion":2,"progress":"in a shape of its own"}"""
        file.writeText(newer)
        val desk = desk()
        val kept = desk.keepPostcards(listOf("taipei-101"))!!
        assertEquals(SaveStatus.ReadOnly(LoadStatus.NewerVersion(2)), kept.status)
        assertEquals(newer, file.readText())
        assertEquals(Notice.NEWER_VERSION, desk.state.value.rail!!.notice)
        assertTrue(file.delete())

        val blocked = File(folder.root, "saves").apply { writeText("") }
        val stuck = desk(RailPassportStore(File(blocked, RailPassportStore.FILE_NAME)))
        assertEquals(SaveStatus.Failed, stuck.keepPostcards(listOf("taipei-101"))!!.status)
        assertEquals(Notice.NOT_SAVED, stuck.state.value.rail!!.notice)
        assertTrue(blocked.delete())
        // The next picture brings the one before along.
        assertEquals(SaveStatus.Written, stuck.keepPostcards(listOf("fukuoka-tower"))!!.status)
        assertNull(stuck.state.value.rail!!.notice)
        assertEquals(setOf("taipei-101", "fukuoka-tower"), RailPassportStore(File(blocked, RailPassportStore.FILE_NAME)).load().progress.postcards)
    }

    @Test
    fun aDamagedPassportIsStillToldOfAfterAPicture() {
        file.writeText("{")
        val desk = desk()
        assertEquals(SaveStatus.Written, desk.keepPostcards(listOf("taipei-101"))!!.status)
        assertEquals(Notice.STARTED_AGAIN, desk.state.value.rail!!.notice)
    }

    @Test
    fun aPicturesNameIsItsMoment_inPlainDigits() {
        val moment = 1_798_443_012_045L
        assertEquals("AlongTheLine_20261228_153012_045.jpg", PhotoPictures.fileName(moment, ZoneId.of("Asia/Taipei")))
        assertEquals("AlongTheLine_20261228_073012_045.jpg", PhotoPictures.fileName(moment, ZoneId.of("UTC")))
        val before = java.util.Locale.getDefault()
        try {
            java.util.Locale.setDefault(java.util.Locale.forLanguageTag("ar-EG-u-nu-arab"))
            assertEquals("AlongTheLine_20261228_153012_045.jpg", PhotoPictures.fileName(moment, ZoneId.of("Asia/Taipei")))
        } finally {
            java.util.Locale.setDefault(before)
        }
    }
}

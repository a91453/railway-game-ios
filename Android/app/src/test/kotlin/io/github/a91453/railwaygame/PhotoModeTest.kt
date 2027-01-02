package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.RailPassportPhotoEvaluator.Guidance
import io.github.a91453.railwaygame.RailPassportPhotoEvaluator.Step
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.tan

/** Decision 2325: the photo mode's choices, and that the map has all of its own back afterwards. */
class PhotoModeTest {
    /** A 3D map that keeps what it is told, as the renderer does. */
    private class FakeMap(
        var camera: PhotoCamera3D = PhotoCamera3D(1_200.0, 18.0, -340.0, 32.5, 580.0),
        /** The map's own tilt at that distance, and its own lens. */
        var ownPitchDeg: Double = 27.0,
        val ownLens: Double = 45.0,
        var isFollowing: Boolean = false,
        var ground: (Float, Float) -> Float = { _, _ -> 0f },
        var knowsGround: Boolean = true,
    ) : PhotoMapPort {
        var isGone = false
        var light = PhotoLightingOverride.FOLLOW_WORLD
        var exposure = PhotoExposureBias.ZERO
        var ends = 0
        val pitchDeg get() = camera.pitchDeg ?: ownPitchDeg

        override fun stand(): PhotoStand? = if (isGone) null else PhotoStand(
            camera, pitchDeg, camera.lens?.let(PhotoMode::lensDegrees) ?: ownLens, Map3DFollowEngine.Viewport(1_080f, 2_340f), isFollowing, { _, _ -> knowsGround }, ground,
        )

        override fun show(camera: PhotoCamera3D) {
            this.camera = camera
        }

        override fun leaveTrain() {
            isFollowing = false
        }

        override fun light(light: PhotoLightingOverride, exposure: PhotoExposureBias) {
            this.light = light
            this.exposure = exposure
        }

        override fun end() {
            ends += 1
            camera = camera.copy(distance = camera.distance.coerceIn(PhotoCamera3D.MAP_DISTANCES), pitchDeg = null, lens = null)
            light(PhotoLightingOverride.FOLLOW_WORLD, PhotoExposureBias.ZERO)
        }

        override fun sight(): PhotoSight? = null
    }

    private fun size(map: FakeMap): Double {
        val lens = map.camera.lens?.let(PhotoMode::lensDegrees) ?: map.ownLens
        return 1.0 / (map.camera.distance * tan(Math.toRadians(lens / 2)))
    }

    private fun region(latitude: Double, longitude: Double, metres: Long = 1_000_000) = WorldRegionInfo(
        null, false, true, metres * 64, metres * 64, Math.round(latitude * 1e7), Math.round(longitude * 1e7), 0, 0,
    )

    private fun scenic(region: WorldRegionInfo) = PhotoScenic.spots(region, SceneGeoFrame.of(region, emptyList()))

    private val spot = PostcardCatalogue.spots.first { it.recommendedEV != PhotoExposureBias.ZERO }
    private fun guidance(spot: PostcardSpot, step: Step = Step.Ready) = Guidance(spot, isCollected = false, step = step, isOnTrain = false)

    @Test
    fun itOpensWhereTheCameraIs_andOnlyOverAMapThatDraws() {
        val mode = PhotoMode()
        val map = FakeMap()
        map.isGone = true
        assertFalse(mode.open(map))
        assertFalse(mode.isOpen)
        map.isGone = false
        val before = map.camera
        assertTrue(mode.open(map))
        assertTrue(mode.isOpen && mode.showsControls)
        assertEquals(PhotoLook(), mode.look)
        assertFalse(mode.look!!.isChanged)
        assertEquals("the view does not move, and its angle is held", before.copy(pitchDeg = 27.0), map.camera)
        assertEquals(PhotoNotice.Kind.HINT, mode.notice!!.kind)
        assertFalse("open already", mode.open(FakeMap()))
    }

    @Test
    fun eachLensDrawsWithItsOwnAngle_fromWhereTheSameSubjectStaysAsLarge() {
        for (lens in PhotoLensPreset.entries) {
            val mode = PhotoMode()
            val map = FakeMap()
            mode.open(map)
            val wanted = size(map)
            mode.choose(lens)
            assertEquals(lens, mode.look!!.lens)
            assertEquals(lens, map.camera.lens)
            assertEquals("$lens", 2 * Math.toDegrees(StrictMath.atan(12.0 / lens.focalLength)), PhotoMode.lensDegrees(lens), 1e-3)
            assertEquals("$lens", wanted, size(map), wanted * 1e-3)
            assertEquals("it looks at the same place", listOf(1_200.0, 18.0, -340.0, 32.5), map.camera.run { listOf(targetX, targetY, targetZ, yawDeg) })
            assertTrue(mode.look!!.isChanged)
        }
        // One lens after another is as if chosen at once.
        val mode = PhotoMode()
        val map = FakeMap()
        mode.open(map)
        val wanted = size(map)
        for (lens in PhotoLensPreset.entries + PhotoLensPreset.entries.reversed()) mode.choose(lens)
        assertEquals(wanted, size(map), wanted * 1e-3)
    }

    @Test
    fun aLongLensGoesNoFartherThanTheScene_andAWideOneNoNearerThanTheGround() {
        val mode = PhotoMode()
        val map = FakeMap(PhotoCamera3D(0.0, 0.0, 0.0, 0.0, 5_200.0))
        mode.open(map)
        mode.choose(PhotoLensPreset.SUPER_TELEPHOTO)
        assertEquals(12_000.0, map.camera.distance, 0.01)
        val near = FakeMap(PhotoCamera3D(0.0, 0.0, 0.0, 0.0, 110.0))
        val other = PhotoMode()
        other.open(near)
        other.choose(PhotoLensPreset.ULTRA_WIDE)
        assertEquals(60.0, near.camera.distance, 0.01)
        assertTrue("the picture keeps an up", near.camera.pitchDeg!! <= PhotoCamera3D.HIGHEST_PITCH)
    }

    @Test
    fun aHillBehindTiltsItOverUntilItsEyeIsClear() {
        val flat = FakeMap()
        PhotoMode().run { open(flat); choose(PhotoLensPreset.TELEPHOTO) }
        val hilly = FakeMap(ground = { _, _ -> 700f })
        PhotoMode().run { open(hilly); choose(PhotoLensPreset.TELEPHOTO) }
        assertEquals(27.0, flat.camera.pitchDeg!!, 1e-3)
        assertTrue(hilly.camera.pitchDeg!! > 27.0)
        assertEquals(flat.camera.distance, hilly.camera.distance, 0.01)
    }

    @Test
    fun theLensOffAgainGivesTheEntrysDistanceAndTilt_whereItLooksNow() {
        val mode = PhotoMode()
        val map = FakeMap()
        mode.open(map)
        mode.choose(PhotoLensPreset.SUPER_TELEPHOTO)
        map.camera = map.camera.copy(targetX = 9_000.0, yawDeg = 200.0, pitchDeg = 60.0)
        mode.choose(null as PhotoLensPreset?)
        assertEquals(PhotoCamera3D(9_000.0, 18.0, -340.0, 200.0, 580.0, 27.0), map.camera)
        assertNull(mode.look!!.lens)
    }

    @Test
    fun theDialStopsAtItsEnds_andATapOnItsFigureGivesZero() {
        val mode = PhotoMode()
        val map = FakeMap()
        mode.open(map)
        val up = List(8) { mode.adjustExposure(1); mode.look!!.exposure.text }
        assertEquals(listOf("+0.3 EV", "+0.7 EV", "+1.0 EV", "+1.3 EV", "+1.7 EV", "+2.0 EV", "+2.0 EV", "+2.0 EV"), up)
        assertEquals(6, map.exposure.steps)
        repeat(20) { mode.adjustExposure(-1) }
        assertEquals("-2.0 EV", mode.look!!.exposure.text)
        assertEquals(-6, map.exposure.steps)
        assertTrue(mode.look!!.isChanged)
        mode.zeroExposure()
        assertEquals("0 EV", mode.look!!.exposure.text)
        assertEquals(PhotoExposureBias.ZERO, map.exposure)
        assertFalse(mode.look!!.isChanged)
        assertEquals(13, PhotoExposureBias.all.size)
    }

    @Test
    fun theFiveLightsGoToTheMap_andKeepTheDial() {
        val mode = PhotoMode()
        val map = FakeMap()
        mode.open(map)
        mode.adjustExposure(2)
        for (light in PhotoLightingOverride.entries.reversed()) {
            mode.choose(light)
            assertEquals(light, mode.look!!.light)
            assertEquals(light, map.light)
            assertEquals(2, map.exposure.steps)
        }
    }

    @Test
    fun resetUndoesEverything_andStaysOpen() {
        val mode = PhotoMode()
        val map = FakeMap()
        mode.open(map)
        val opened = map.camera
        mode.choose(PhotoLensPreset.WIDE)
        mode.choose(PhotoLightingOverride.NIGHT)
        mode.adjustExposure(-4)
        mode.reset()
        assertTrue(mode.isOpen)
        assertEquals(PhotoLook(), mode.look)
        assertEquals(opened, map.camera)
        assertEquals(PhotoLightingOverride.FOLLOW_WORLD to PhotoExposureBias.ZERO, map.light to map.exposure)
        // With no lens chosen the camera stays where a finger moved it.
        map.camera = map.camera.copy(targetX = 77.0, distance = 900.0)
        mode.choose(PhotoLightingOverride.DAWN)
        mode.reset()
        assertEquals(77.0, map.camera.targetX, 0.0)
        assertEquals(900.0, map.camera.distance, 0.0)
    }

    @Test
    fun leavingGivesTheMapItsWholeCameraAndLightBack() {
        for (lens in PhotoLensPreset.entries + null) {
            val mode = PhotoMode()
            val map = FakeMap()
            val before = map.camera
            mode.open(map)
            if (lens != null) mode.choose(lens)
            mode.choose(PhotoLightingOverride.DUSK)
            mode.adjustExposure(5)
            map.camera = map.camera.copy(targetX = -5_000.0, yawDeg = 190.0, pitchDeg = 70.0)
            mode.close()
            assertEquals("$lens", before, map.camera)
            assertEquals(PhotoLightingOverride.FOLLOW_WORLD to PhotoExposureBias.ZERO, map.light to map.exposure)
            assertEquals(1, map.ends)
            assertFalse(mode.isOpen)
            assertNull(mode.look)
            assertNull(mode.notice)
            assertNull(mode.guidance)
        }
    }

    @Test
    fun withATrainTheLensOnlyDraws_andLeavingStaysWithTheTrain() {
        val mode = PhotoMode()
        val map = FakeMap(isFollowing = true)
        mode.open(map)
        mode.choose(PhotoLensPreset.SUPER_TELEPHOTO)
        assertEquals("it keeps its place behind the train", 580.0, map.camera.distance, 0.0)
        assertEquals(PhotoLensPreset.SUPER_TELEPHOTO, map.camera.lens)
        mode.choose(null as PhotoLensPreset?)
        assertEquals(580.0, map.camera.distance, 0.0)
        // The train has gone on meanwhile, and a finger turned the view.
        map.camera = map.camera.copy(targetX = 3_000.0, targetY = 30.0, targetZ = 40.0, distance = 300.0, yawDeg = 10.0)
        mode.close()
        assertEquals(PhotoCamera3D(3_000.0, 30.0, 40.0, 32.5, 580.0), map.camera)
    }

    @Test
    fun anotherMapKeepsItsOwnPlace_withNoLensOrLightLeftOnIt() {
        val mode = PhotoMode()
        val map = FakeMap()
        mode.open(map)
        mode.choose(PhotoLensPreset.SUPER_TELEPHOTO)
        mode.choose(PhotoLightingOverride.NIGHT)
        mode.adjustExposure(6)
        map.camera = map.camera.copy(targetX = 50.0, distance = 9_000.0)
        mode.worldChanged()
        assertFalse(mode.isOpen)
        assertEquals(PhotoCamera3D(50.0, 18.0, -340.0, 32.5, 5_200.0), map.camera)
        assertEquals(PhotoLightingOverride.FOLLOW_WORLD to PhotoExposureBias.ZERO, map.light to map.exposure)
        mode.worldChanged()
        assertEquals("closed, it has nothing to give back", 1, map.ends)
        // The map itself gone: nothing is asked of it any more, and the mode opens anew.
        mode.open(map)
        mode.mapGone()
        assertEquals(1, map.ends)
        assertFalse(mode.isOpen)
        assertTrue(mode.open(FakeMap()))
    }

    @Test
    fun closedItDoesNothing() {
        val mode = PhotoMode()
        mode.choose(PhotoLensPreset.WIDE)
        mode.choose(PhotoLightingOverride.DAWN)
        mode.adjustExposure(1)
        mode.zeroExposure()
        mode.reset()
        mode.apply(spot)
        mode.toggleControls()
        mode.guide(guidance(spot))
        mode.close()
        assertNull(mode.look)
        assertNull(mode.guidance)
        assertTrue(mode.showsControls)
        assertFalse(mode.beginTaking())
        mode.taken(isSaved = true, kept = null, language = AdvisorLanguage.ENGLISH)
        assertNull("closed before the picture was in", mode.notice)
    }

    // The buttons and the postcard

    @Test
    fun aTapOnTheMapPutsTheButtonsAway_andChangesNothingElse() {
        val mode = PhotoMode()
        val map = FakeMap()
        mode.open(map)
        mode.choose(PhotoLensPreset.STREET)
        val look = mode.look
        val camera = map.camera
        mode.toggleControls()
        assertFalse(mode.showsControls)
        assertTrue(mode.isOpen)
        assertEquals(look, mode.look)
        assertEquals(camera, map.camera)
        mode.toggleControls()
        assertTrue(mode.showsControls)
        mode.toggleControls()
        mode.showControls()
        assertTrue(mode.showsControls)
        mode.toggleControls()
        mode.close()
        mode.open(map)
        assertTrue("they are there whenever it opens", mode.showsControls)
    }

    @Test
    fun theTipStaysWithItsPostcard() {
        val mode = PhotoMode()
        mode.open(FakeMap())
        mode.toggleTip()
        assertFalse("no postcard, no tip", mode.showsTip)
        mode.guide(guidance(spot, Step.TiltUp))
        mode.toggleTip()
        assertTrue(mode.showsTip)
        mode.guide(guidance(spot, Step.Ready))
        assertTrue(mode.showsTip)
        assertEquals(Step.Ready, mode.guidance!!.step)
        mode.guide(guidance(PostcardCatalogue.spots.first { it != spot }))
        assertFalse(mode.showsTip)
        mode.toggleTip()
        mode.guide(null)
        assertFalse(mode.showsTip)
        assertNull(mode.guidance)
    }

    @Test
    fun oneTapTakesAPostcardsLensAndExposure_andLeavesTheHour() {
        for (spot in PostcardCatalogue.spots) {
            val mode = PhotoMode()
            val map = FakeMap()
            mode.open(map)
            mode.choose(PhotoLightingOverride.NIGHT)
            assertFalse(mode.isApplied(spot))
            mode.apply(spot)
            assertTrue(spot.id, mode.isApplied(spot))
            assertEquals(PhotoLook(spot.recommendedLens, PhotoLightingOverride.NIGHT, spot.recommendedEV), mode.look)
            assertEquals(spot.recommendedLens, map.camera.lens)
            assertEquals(spot.recommendedEV, map.exposure)
            val camera = map.camera
            mode.apply(spot)
            assertEquals("once is enough", camera, map.camera)
            mode.adjustExposure(if (spot.recommendedEV.steps > 0) -1 else 1)
            assertFalse(mode.isApplied(spot))
        }
    }

    // The shutter's word

    private fun saved(status: RailPassportStore.SaveStatus, vararg events: RailPassportEvent) =
        RailPassportStore.SaveResult(RailPassportProgress.of(postcards = setOf("taipei-101")), status, events.toList())

    @Test
    fun onePictureAtATime_andWhatBecameOfItIsSaid() {
        val mode = PhotoMode()
        mode.open(FakeMap())
        val taken = RailPassportEvent.PostcardTaken("taipei-101")
        val stamp = RailPassportEvent.StampUnlocked("tw:city:north")
        fun shoot(isSaved: Boolean, kept: RailPassportStore.SaveResult?): PhotoNotice {
            assertTrue(mode.beginTaking())
            assertFalse("one at a time", mode.beginTaking())
            mode.taken(isSaved, kept, AdvisorLanguage.TRADITIONAL_CHINESE)
            assertFalse(mode.isTaking)
            return mode.notice!!
        }
        val first = shoot(true, saved(RailPassportStore.SaveStatus.Written, taken, stamp))
        assertEquals(PhotoNotice.Kind.PASSPORT, first.kind)
        val firstText = checkNotNull(first.text)
        assertEquals(2, firstText.lines().size)
        assertTrue(firstText.startsWith("收集到明信片："))
        assertEquals(1, mode.postcardsKept)
        // Again: it is in the passport already, so there is nothing to celebrate.
        val again = shoot(true, saved(RailPassportStore.SaveStatus.Unchanged))
        assertEquals(PhotoNotice.Kind.SAVED, again.kind)
        assertNull(again.text)
        assertEquals(1, mode.postcardsKept)
        assertNotEquals("told anew", first.serial, again.serial)
        assertEquals(PhotoNotice.Kind.SAVED, shoot(true, null).kind)
        assertEquals(PhotoNotice.Kind.NOT_SAVED, shoot(false, null).kind)
        val both = shoot(false, saved(RailPassportStore.SaveStatus.Written, taken))
        assertEquals("the postcard counts all the same", PhotoNotice.Kind.NOT_SAVED, both.kind)
        assertTrue(both.text!!.startsWith("收集到明信片："))
        assertEquals(PhotoNotice.Kind.PASSPORT_NOT_KEPT, shoot(true, saved(RailPassportStore.SaveStatus.Failed)).kind)
        assertEquals(2, mode.postcardsKept)
        // A notice goes by its own number: an old one's time does not take the next away.
        val last = mode.notice!!
        mode.sayNothing(first.serial)
        assertEquals(last, mode.notice)
        mode.sayNothing(last.serial)
        assertNull(mode.notice)
    }

    @Test
    fun theCompositionLinesAreOffAtFirst_andStayAsChosenUntilTheMapIsGone() {
        val mode = PhotoMode()
        mode.changeGrid()
        assertEquals("closed, it changes nothing", PhotoCompositionGrid.OFF, mode.grid)
        assertTrue(mode.open(FakeMap()))
        assertEquals(PhotoCompositionGrid.OFF, mode.grid)
        mode.changeGrid()
        assertEquals(PhotoCompositionGrid.THIRDS, mode.grid)
        assertFalse("not the picture's look", mode.look!!.isChanged)
        mode.toggleControls()
        assertEquals("the buttons are away, the lines are not", PhotoCompositionGrid.THIRDS, mode.grid)
        mode.reset()
        mode.changeGrid()
        mode.close()
        assertTrue(mode.open(FakeMap()))
        assertEquals(PhotoCompositionGrid.THIRDS_AND_CROSS, mode.grid)
        mode.worldChanged()
        assertEquals("another map", PhotoCompositionGrid.THIRDS_AND_CROSS, mode.grid)
        mode.mapGone()
        assertEquals("the 3D map is closed", PhotoCompositionGrid.OFF, mode.grid)
        assertTrue(mode.open(FakeMap()))
        repeat(3) { mode.changeGrid() }
        assertEquals("round again", PhotoCompositionGrid.OFF, mode.grid)
    }

    // The camera's own rules

    @Test
    fun aHeldAngleClearsTheGround_andStaysWithinWhatAFingerMayTurn() {
        fun clear(pitch: Double, ground: (Double, Double) -> Double) = PhotoCamera3D.clearPitch(pitch, 0.0, 0.0, 0.0, 0.0, 1_000.0, ground)
        assertEquals(30.0, clear(30.0) { _, _ -> 0.0 }, 0.0)
        assertEquals("ground that is not known holds nothing back", 30.0, clear(30.0) { _, _ -> Double.NaN }, 0.0)
        // 1,000 m at 45° is 707 m up: a hill of 690 leaves it, one of 700 does not.
        assertEquals(45.0, clear(45.0) { _, _ -> 690.0 }, 0.0)
        assertEquals(46.0, clear(45.0) { _, _ -> 700.0 }, 0.0)
        assertEquals(PhotoCamera3D.HIGHEST_PITCH, clear(45.0) { _, _ -> 5_000.0 }, 0.0)
        assertEquals(10.0, PhotoCamera3D.heldPitch(-20.0), 0.0)
        assertEquals(88.0, PhotoCamera3D.heldPitch(90.0), 0.0)
        assertTrue(PhotoCamera3D.heldPitch(Double.NaN).isFinite())
    }

    @Test
    fun fingersMoveALongLensMoreSlowly() {
        val own = 45.0
        val reaches = PhotoLensPreset.entries.map { PhotoCamera3D.reach(PhotoMode.lensDegrees(it), own) }
        assertEquals(reaches.sortedDescending(), reaches)
        assertTrue(reaches.first() > 1.0 && reaches.last() < 0.2)
        assertEquals(1.0, PhotoCamera3D.reach(own, own), 1e-9)
        assertEquals(1.0, PhotoCamera3D.reach(Double.NaN, own), 0.0)
    }

    @Test
    fun everyLensHasItsWordsInThreeLanguages() {
        for (language in DisplayLanguage.entries) {
            val words = PhotoLensPreset.entries.map { it.title(language) to it.hint(language) }
            assertEquals(7, words.toSet().size)
            assertTrue(words.all { (title, hint) -> title.isNotBlank() && hint.isNotBlank() })
        }
    }

    // Decision 2581: the scenic spots

    @Test
    fun eachMapHasItsOwnScenicSpots_whereTheyAreInItsScene() {
        val counts = mapOf((23.7 to 121.0) to 6, (22.35 to 114.15) to 1, (32.8 to 130.8) to 2, (34.9 to 135.7) to 2, (66.5 to 26.4) to 1)
        for ((anchor, count) in counts) {
            val region = region(anchor.first, anchor.second)
            val frame = SceneGeoFrame.of(region, emptyList())!!
            val spots = scenic(region)
            assertEquals("$anchor", count, spots.size)
            for (spot in spots) {
                assertEquals(spot.preset.longitude, frame.longitude(spot.x), 1e-6)
                assertEquals(spot.preset.latitude, frame.latitude(spot.z), 1e-6)
            }
        }
        assertEquals("only those on the map", listOf("tw-taipei-elevated"), scenic(region(25.0477, 121.5171, metres = 8_000)).map { it.preset.id })
        assertTrue("no real place", scenic(region(0.0, 0.0)).isEmpty())
        assertTrue(PhotoScenic.spots(null, null).isEmpty())
    }

    @Test
    fun eachTapGoesToTheNextScenicSpot_andSaysWhatItShows() {
        val spots = scenic(region(23.7, 121.0))
        val mode = PhotoMode()
        val map = FakeMap()
        mode.open(map)
        for (spot in spots + spots) {
            mode.goToScenic(spots, AdvisorLanguage.TRADITIONAL_CHINESE)
            assertEquals(spot.x, map.camera.targetX, 1e-6)
            assertEquals(spot.z, map.camera.targetZ, 1e-6)
            assertEquals(spot.preset.bearingDegrees, map.camera.yawDeg, 1e-6)
            assertEquals(90.0 - spot.preset.pitchDegrees, map.camera.pitchDeg!!, 1e-6)
            assertEquals("as large as through iOS's 35 degrees", spot.preset.distanceMeters * tan(Math.toRadians(17.5)) / tan(Math.toRadians(22.5)), map.camera.distance, 0.1)
            val notice = mode.notice!!
            assertEquals(PhotoNotice.Kind.SCENIC, notice.kind)
            assertEquals(spot.preset.titleZH, notice.title)
            assertEquals(spot.preset.descriptionZH, notice.text)
            assertTrue("longer to read", notice.millis > PhotoMode.NOTICE_MILLIS)
            assertEquals("the picture's light alone", spot.light, map.light)
            assertEquals(spot.light, mode.look!!.light)
        }
        assertEquals(PhotoLightingOverride.DUSK, spots.first { it.preset.id == "tw-changhua-roundhouse" }.light)
        // The mode gives back what it found.
        mode.close()
        assertEquals(1_200.0, map.camera.targetX, 0.0)
        assertEquals(580.0, map.camera.distance, 0.0)
        assertEquals(PhotoLightingOverride.FOLLOW_WORLD, map.light)
    }

    @Test
    fun aLensChosenFramesTheScenicSpotTheSame_andOffAgainGivesTheSpotsOwn() {
        val spots = scenic(region(23.7, 121.0))
        val plain = FakeMap()
        PhotoMode().run { open(plain); goToScenic(spots, AdvisorLanguage.ENGLISH) }
        val mode = PhotoMode()
        val map = FakeMap()
        mode.open(map)
        mode.choose(PhotoLensPreset.TELEPHOTO)
        mode.goToScenic(spots, AdvisorLanguage.ENGLISH)
        assertEquals(PhotoLensPreset.TELEPHOTO, map.camera.lens)
        assertEquals(size(plain), size(map), size(plain) * 1e-3)
        mode.choose(null as PhotoLensPreset?)
        assertEquals(plain.camera, map.camera)
    }

    @Test
    fun theScenicSpotsGroundIsTakenOnceItsLandHasCome_unlessTheCameraWasMovedOn() {
        val spots = scenic(region(23.7, 121.0))
        for (isMoved in listOf(false, true)) {
            val mode = PhotoMode()
            val map = FakeMap(ground = { _, _ -> 6f }, knowsGround = false)
            mode.open(map)
            mode.goToScenic(spots, AdvisorLanguage.JAPANESE)
            assertEquals(6.0, map.camera.targetY, 0.0)
            assertTrue(mode.isSettling)
            mode.settle()
            assertTrue("still to come", mode.isSettling)
            if (isMoved) map.camera = map.camera.copy(targetX = map.camera.targetX + 400)
            map.ground = { _, _ -> 300f }
            map.knowsGround = true
            val before = map.camera
            mode.settle()
            assertFalse(mode.isSettling)
            assertEquals(if (isMoved) before else before.copy(targetY = 300.0), map.camera)
        }
        val mode = PhotoMode()
        mode.open(FakeMap())
        mode.goToScenic(spots, AdvisorLanguage.JAPANESE)
        assertFalse("its land is here already", mode.isSettling)
    }

    @Test
    fun aMapWithNoneSaysSo_andTheCameraStays() {
        val mode = PhotoMode()
        val map = FakeMap()
        mode.goToScenic(scenic(region(23.7, 121.0)), AdvisorLanguage.ENGLISH)
        assertNull("the mode is closed", mode.notice)
        mode.open(map)
        val before = map.camera
        mode.goToScenic(emptyList(), AdvisorLanguage.ENGLISH)
        assertEquals(PhotoNotice.Kind.NO_SCENIC, mode.notice!!.kind)
        assertEquals(before, map.camera)
        assertEquals(PhotoLightingOverride.FOLLOW_WORLD, map.light)
    }
}

package io.github.a91453.railwaygame

import java.io.File
import java.security.MessageDigest
import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2223: the opening festival as iOS has it (`OpeningEventTests.swift`), by the device's date, and never in a save. */
class OpeningEventEngineTest {
    private val taipei = ZoneId.of("Asia/Taipei")
    private fun at(text: String, zone: ZoneId = taipei): Long = LocalDateTime.parse(text).atZone(zone).toInstant().toEpochMilli()
    private val all = OpeningMission.entries.toList()
    private val everything = OpeningFacts(hasLineOnTime = true, stamps = 5, deed = OpeningDeed.DROVE)

    // region The source

    @Test
    fun theSwiftItWasPortedFrom_isTheSwiftThereIs() {
        val bytes = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/OpeningEvent.swift").readBytes()
        val hash = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        assertEquals(
            "OpeningEvent.swift changed: carry the change over to OpeningEventEngine.kt, then lock the new one",
            "43a083d3d79b1a73ab24f988764ea1e2ed84436e733820eeba5ea42289a3da5f", hash,
        )
    }

    // endregion
    // region The days

    @Test
    fun theFestivalRunsFrom7To31January_byThePlayersOwnMidnight() {
        for ((text, on) in listOf(
            "2027-01-06T23:59:59.999" to false, "2027-01-07T00:00:00" to true, "2027-01-31T23:59:59.999" to true,
            "2027-02-01T00:00:00" to false, "2026-12-15T12:00:00" to false, "2027-02-15T12:00:00" to false,
            "2028-01-15T12:00:00" to true, "2027-01-01T00:00:00" to false,
        )) assertEquals(text, on, OpeningEventEngine.isOn(at(text), taipei))
        // Half past midnight on the 7th in Taipei is still the 6th in London, and there the event is not on.
        val early = at("2027-01-07T00:30:00")
        assertTrue(OpeningEventEngine.isOn(early, taipei))
        assertFalse(OpeningEventEngine.isOn(early, ZoneId.of("UTC")))
        assertEquals("1/7–1/31", OpeningEventEngine.PERIOD_TEXT)
    }

    @Test
    fun theDecorationsFollowTheFestivalAndTheSwitch() {
        assertTrue(OpeningEventEngine.showsDecorations(at("2027-01-15T12:00:00"), taipei, switchedOn = true))
        assertFalse(OpeningEventEngine.showsDecorations(at("2027-01-15T12:00:00"), taipei, switchedOn = false))
        assertFalse(OpeningEventEngine.showsDecorations(at("2027-02-01T12:00:00"), taipei, switchedOn = true))
    }

    // endregion
    // region The missions

    @Test
    fun threeMissions_inIosOrder_andWhatTheyGive() {
        assertEquals(listOf("firstRun", "drive", "stamps"), all.map { it.id })
        assertEquals(listOf("stamps"), all.filter { it.unlocksLivery }.map { it.id })
        assertEquals(listOf("drive"), all.filter { it.marksPostcards }.map { it.id })
        assertEquals(OpeningMission.DRIVE, OpeningMission.named("drive"))
        assertNull(OpeningMission.named("other"))
    }

    @Test
    fun theFirstRun_isALineOnTime_andNothingElse() {
        assertEquals(emptyList<OpeningMission>(), all.filter { it.isMetBy(OpeningFacts()) })
        assertEquals(listOf(OpeningMission.FIRST_RUN), all.filter { it.isMetBy(OpeningFacts(hasLineOnTime = true)) })
        assertNull(OpeningMission.FIRST_RUN.progressOf(everything))
    }

    @Test
    fun theOtherTwo_readWhatThePlayerDidAndTheStamps() {
        val (_, drive, stamps) = all
        // Following a train is enough: Android has no handle to take yet.
        for (deed in listOf(OpeningDeed.DROVE, OpeningDeed.RODE)) {
            assertEquals(listOf(drive), all.filter { it.isMetBy(OpeningFacts(deed = deed)) })
        }
        assertEquals(listOf(stamps), all.filter { it.isMetBy(OpeningFacts(deed = OpeningDeed.PHOTOGRAPHED_LANDMARK)) })
        assertFalse(stamps.isMetBy(OpeningFacts(stamps = 4)))
        assertTrue(stamps.isMetBy(OpeningFacts(stamps = 5)))
        assertEquals(OpeningProgress(4, 5), stamps.progressOf(OpeningFacts(stamps = 4)))
        assertEquals("no more than it asks for", OpeningProgress(5, 5), stamps.progressOf(OpeningFacts(stamps = 12)))
        assertNull(drive.progressOf(OpeningFacts()))
    }

    // endregion
    // region A train on time

    /** Trains [ids], each a row of the 3D map's buffer. */
    private fun trains(vararg ids: Long) = FloatArray(ids.size * GameCoreNative.TRAIN_3D_STRIDE).also { rows ->
        ids.forEachIndexed { row, id -> rows[row * GameCoreNative.TRAIN_3D_STRIDE] = id.toFloat() }
    }

    @Test
    fun aTrainOnTime_isOneOfALine_noMoreThanTwoMinutesLate() {
        assertEquals(120.0, OnTimeTrainLook.ON_TIME_SECONDS, 0.0)
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/CompanyRank.swift").readText()
        assertTrue("public static let onTimeSeconds: Int64 = 120\n" in swift)
        fun look(late: Double?) = OnTimeTrainLook().look(trains(7), 1) { late }
        assertTrue(look(0.0))
        assertTrue(look(120.0))
        assertFalse(look(121.0))
        assertFalse("of no line, or without a service", look(null))
        assertFalse("no train out", OnTimeTrainLook().look(trains(), 0) { 0.0 })
    }

    @Test
    fun aLargeFleet_isAskedAFewAtATime_andAll() {
        val look = OnTimeTrainLook(perLook = 4)
        val rows = trains(*LongArray(10) { it + 1L })
        val asked = ArrayList<Long>()
        fun once(onTime: Long? = null) = look.look(rows, 10) { id -> asked += id; if (id == onTime) 60.0 else 600.0 }
        repeat(3) { assertFalse(once()) }
        assertEquals((1L..10L).toList() + listOf(1L, 2L), asked)
        // Once found, it is asked first and the rest are left alone, until it is late.
        assertTrue((0 until 3).any { once(onTime = 9) })
        asked.clear()
        assertTrue(once(onTime = 9))
        assertEquals(listOf(9L), asked)
        asked.clear()
        assertFalse(once())
        assertEquals(5, asked.size)
        assertFalse("gone from the track, it is not asked", look.look(trains(3), 1) { id -> assertEquals(3L, id); null })
    }

    // endregion
    // region The badges

    @Test
    fun badgesAreEarnedAtOnce_duringTheFestival_andOnce() {
        val store = InMemoryOpeningEventStore()
        val none = OpeningEventRecords.read(store)
        assertEquals(emptyList<OpeningMission>(), none.earn(everything, at("2027-01-06T23:59:00"), taipei, store).missions)
        assertEquals(emptyList<OpeningMission>(), none.earn(everything, at("2027-02-01T00:00:00"), taipei, store).missions)
        assertNull("nothing is written", store.records)
        val (kept, given) = none.earn(everything, at("2027-01-07T00:00:00"), taipei, store)
        assertEquals("all on the first day", all, given)
        assertTrue(kept.hasAllBadges && kept.hasLivery && kept.hasPostcardMark)
        assertEquals("once", emptyList<OpeningMission>(), kept.earn(everything, at("2027-01-08T12:00:00"), taipei, store).missions)
        assertEquals("not again the next year", emptyList<OpeningMission>(), kept.earn(everything, at("2028-01-08T12:00:00"), taipei, store).missions)
        val read = OpeningEventRecords.read(store)
        assertEquals("read back", all, read.badges)
        assertEquals(at("2027-01-07T00:00:00"), read.earned["firstRun"])
        assertEquals(kept, read)
    }

    @Test
    fun oneBadgeAtATime_keepsTheOthers_andGivesOnlyItsOwn() {
        val store = InMemoryOpeningEventStore()
        val first = OpeningEventRecords.read(store).earn(OpeningFacts(hasLineOnTime = true), at("2027-01-10T12:00:00"), taipei, store).records
        assertEquals(listOf(OpeningMission.FIRST_RUN), first.badges)
        assertFalse(first.hasLivery || first.hasPostcardMark || first.hasAllBadges)
        val second = first.earn(OpeningFacts(hasLineOnTime = true, deed = OpeningDeed.RODE), at("2027-01-11T12:00:00"), taipei, store)
        assertEquals("the first is not given again", listOf(OpeningMission.DRIVE), second.missions)
        assertTrue(second.records.hasPostcardMark && !second.records.hasLivery)
        assertEquals("""{"earned":{"drive":${at("2027-01-11T12:00:00")},"firstRun":${at("2027-01-10T12:00:00")}},"version":1}""", store.records)
    }

    @Test
    fun whatCannotBeRead_isSetAside_notLost() {
        for (damaged in listOf("not json", "", "[]", """{"version":0,"earned":{}}""", """{"version":1}""", """{"earned":{}}""", """{"version":1,"earned":{"drive":"x"}}""")) {
            assertEquals(damaged, OpeningEventRecords.DecodeResult.Damaged, OpeningEventRecords.decode(damaged))
            val store = InMemoryOpeningEventStore(damaged)
            val none = OpeningEventRecords.read(store)
            assertEquals(damaged, emptyMap<String, Long>(), none.earned)
            assertEquals(damaged, listOf(OpeningMission.STAMPS), none.earn(OpeningFacts(stamps = 5), at("2027-01-09T12:00:00"), taipei, store).missions)
            assertEquals(damaged, store.damaged)
            assertEquals(damaged, listOf(OpeningMission.STAMPS), OpeningEventRecords.read(store).badges)
        }
    }

    @Test
    fun aNewerVersionsRecords_areNeverWrittenOver() {
        val newer = """{"earned":{"drive":5,"other":6},"version":2}"""
        assertEquals(OpeningEventRecords.DecodeResult.NewerVersion(2L), OpeningEventRecords.decode(newer))
        val store = InMemoryOpeningEventStore(newer)
        val none = OpeningEventRecords.read(store)
        assertEquals(emptyMap<String, Long>(), none.earned)
        assertEquals(all, none.earn(everything, at("2027-01-09T12:00:00"), taipei, store).records.badges)
        assertEquals(newer, store.records)
        assertNull(store.damaged)
    }

    @Test
    fun aNewerVersionWithChangedSchema_isLeftUntouchedAndNotSetAside() {
        val newer = """{"version":99,"badges":[{"id":"firstRun","awardedAt":1800000000000}]}"""
        assertEquals(OpeningEventRecords.DecodeResult.NewerVersion(99L), OpeningEventRecords.decode(newer))
        val store = InMemoryOpeningEventStore(newer)
        val none = OpeningEventRecords.read(store)
        assertEquals(emptyMap<String, Long>(), none.earned)
        assertEquals(all, none.earn(everything, at("2027-01-09T12:00:00"), taipei, store).records.badges)
        assertEquals(newer, store.records)
        assertNull(store.damaged)
        assertEquals("never overwritten with v1", emptyMap<String, Long>(), OpeningEventRecords.read(store).earned)
    }

    @Test
    fun whatWasWrittenMeanwhile_isKept_withTheEarlierMoment() {
        val store = InMemoryOpeningEventStore()
        val stale = OpeningEventRecords.read(store)
        stale.earn(OpeningFacts(deed = OpeningDeed.RODE), at("2027-01-08T12:00:00"), taipei, store)
        val merged = stale.earn(OpeningFacts(hasLineOnTime = true, deed = OpeningDeed.RODE), at("2027-01-09T12:00:00"), taipei, store).records
        assertEquals(mapOf("drive" to at("2027-01-08T12:00:00"), "firstRun" to at("2027-01-09T12:00:00")), merged.earned)
        assertEquals(merged, OpeningEventRecords.read(store))
    }

    // endregion
    // region The festival in the game

    private inner class Game(var now: Long, val store: InMemoryOpeningEventStore = InMemoryOpeningEventStore()) {
        val festival = OpeningFestival(store, now = { now }, zone = { taipei })
    }

    @Test
    fun theGameIsTold_andTheFireworksGoUpOnce() {
        val game = Game(at("2027-02-10T12:00:00"))
        game.festival.look(everything)
        assertEquals("nothing outside the festival", emptyMap<String, Long>(), game.festival.records.earned)
        assertFalse(game.festival.isOn)
        assertNull(game.festival.notice)
        assertFalse(game.festival.show.take())

        game.now = at("2028-01-10T12:00:00")
        game.festival.look(OpeningFacts(hasLineOnTime = true))
        assertTrue(game.festival.isOn)
        assertEquals(OpeningNotice.BadgeEarned(OpeningMission.FIRST_RUN), game.festival.notice)
        assertTrue(game.festival.show.take())
        assertFalse("one show", game.festival.show.take())
        game.festival.look(OpeningFacts(hasLineOnTime = true))
        assertFalse("nor for a badge already there", game.festival.show.take())

        game.festival.look(OpeningFacts(deed = OpeningDeed.RODE))
        game.festival.look(OpeningFacts(deed = OpeningDeed.PHOTOGRAPHED_LANDMARK))
        assertTrue(game.festival.records.hasAllBadges)
        assertTrue(game.festival.show.take())
        // Each is told of in turn.
        val told = generateSequence { game.festival.notice?.also { game.festival.dismissNotice() } }.toList()
        assertEquals(all.map(OpeningNotice::BadgeEarned), told)
        assertEquals("the next game has them too", all, OpeningFestival(game.store, { game.now }, { taipei }).records.badges)
    }

    @Test
    fun itIsToldOfOnceAFestival() {
        assertNull(OpeningEventEngine.announcement(at("2027-01-06T12:00:00"), taipei, null))
        assertEquals("2027", OpeningEventEngine.announcement(at("2027-01-07T12:00:00"), taipei, ""))
        assertNull(OpeningEventEngine.announcement(at("2027-01-20T12:00:00"), taipei, "2027"))
        assertEquals("2028", OpeningEventEngine.announcement(at("2028-01-07T12:00:00"), taipei, "2027"))
        val game = Game(at("2027-01-07T12:00:00"))
        game.festival.announce()
        game.festival.announce()
        assertEquals(OpeningNotice.Opened, game.festival.notice)
        game.festival.dismissNotice()
        assertNull(game.festival.notice)
        assertEquals("2027", game.store.toldYear)
        assertFalse("no fireworks for that", game.festival.show.take())
    }

    @Test
    fun theDateIsLookedAtAgain_whileTheGameIsOpen() {
        val game = Game(at("2027-01-31T23:59:59"))
        assertTrue(game.festival.isOn)
        game.now += 1_000
        game.festival.refresh()
        assertFalse(game.festival.isOn)
    }

    // endregion
    // region The photo

    private val region = WorldRegionInfo("taiwan", false, true, 640_000, 640_000, 250_477_000L, 1_215_170_000L, 0, 0)
    private val frame = SceneGeoFrame.of(region, emptyList())!!
    private val places = OpeningLandmarkPhoto.BUNDLED
    private val tower = places.first { it.name == "taipei101" }

    private fun camera(place: OpeningLandmark, distance: Double, east: Double = 0.0, yaw: Double = 0.0, pitch: Double = 35.0) = CameraOrbitalState(
        frame.sceneX(place.longitude) + east, OpeningLandmarkPhoto.GROUND + place.height / 2, frame.sceneZ(place.latitude),
        yaw, pitch, distance, 1_080, 2_160,
    )

    private fun shows(place: OpeningLandmark, camera: CameraOrbitalState) = OpeningLandmarkPhoto.showsLandmark(listOf(place), frame, camera)

    @Test
    fun aPhotoShowsALandmark_closeEnoughAndInThePicture() {
        for (place in places) for (yaw in listOf(0.0, 90.0, 200.0)) {
            assertTrue(place.name, shows(place, camera(place, 400.0, yaw = yaw)))
            assertFalse("${place.name}: a dot", shows(place, camera(place, 20_000.0, yaw = yaw)))
            assertFalse("${place.name}: out of the picture", shows(place, camera(place, 300.0, east = 1_500.0, yaw = yaw, pitch = 80.0)))
        }
        // As large as 0.04 of its distance: the tower's 508 m from 12.7 km.
        assertTrue(shows(tower, camera(tower, 12_600.0)))
        assertFalse(shows(tower, camera(tower, 12_800.0)))
        // Behind the camera: 1 km north of the tower, looking north.
        val north = camera(tower, 300.0, pitch = 10.0).let { it.copy(targetZ = it.targetZ - 1_300) }
        assertFalse(shows(tower, north))
        assertTrue(shows(tower, north.copy(yawDeg = 180.0, targetZ = north.targetZ + 600)))
        assertFalse("a map with no place on the Earth", OpeningLandmarkPhoto.showsLandmark(places, null, camera(tower, 400.0)))
        assertFalse(shows(tower, camera(tower, 400.0).copy(viewportWidth = 0)))
        assertFalse(shows(tower, camera(tower, Double.NaN)))
        assertFalse("none there", OpeningLandmarkPhoto.showsLandmark(emptyList(), frame, camera(tower, 400.0)))
    }

    @Test
    fun theLandmarks_areThoseTheTaipeiPackDraws_whereAndAsLargeAsItDrawsThem() {
        assertEquals(BUNDLED_TAIPEI_LANDMARKS, places.map { it.name }.toSet())
        val pack = Scene3DAsset.loadPack(File(StringsAndWiringTestSources.mainDir(), "assets/${Scene3DAsset.TAIPEI_PACK_PATH}")) { it == "taipei_landmarks" }
        val mesh = pack.getValue("taipei_landmarks")
        // Each landmark's vertices carry its number times 17 (`AndroidScene3DPack.swift`).
        val low = FloatArray(places.size) { Float.MAX_VALUE }
        val high = FloatArray(places.size) { -Float.MAX_VALUE }
        for (vertex in 0 until mesh.vertexCount) {
            val at = vertex * Scene3DAsset.VERTEX_STRIDE_BYTES
            val number = (mesh.vertices.get(at + 33).toInt() and 0xFF) / 17
            val up = mesh.vertices.getFloat(at + 4)
            low[number] = minOf(low[number], up)
            high[number] = maxOf(high[number], up)
        }
        places.forEachIndexed { number, place -> assertEquals(place.name, place.height, (high[number] - low[number]).toDouble(), 0.2) }
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DTaipeiLandmarks.swift").readText()
        for (place in places.filter { !it.name.startsWith("tw-") }) {
            assertTrue(place.name, "case .${place.name}: ${place.latitude}" in swift && "case .${place.name}: ${place.longitude}" in swift)
        }
        val gates = listOf("North", "East", "South", "SmallSouth")
            .joinToString("\n") { StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DTaipei${it}Gate.swift").readText() }
        for (place in places.filter { it.name.startsWith("tw-") }) {
            assertTrue(place.name, "latitude: ${place.latitude}, longitude: ${place.longitude}" in gates)
        }
    }

    @Test
    fun aDownloadedRegionsLandmarks_countToo_butNotTheirWoods() {
        val anchors = listOf(RegionalLandmarkAnchor("tower", 34.6525, 135.5063, 0f), RegionalLandmarkAnchor(LANDMARKS_NOT_DRAWN.first(), 34.0, 135.0, 0f))
        assertEquals(listOf(OpeningLandmark("tower", 34.6525, 135.5063, 40.0, 60.0)), OpeningLandmarkPhoto.ofAnchors(anchors))
        assertEquals(places, openingLandmarksOf(region, null))
        assertEquals("Taipei's are not on another map", emptyList<OpeningLandmark>(), openingLandmarksOf(region.copy(regionId = "kansai", anchorLatitudeE7 = 347_024_960L, anchorLongitudeE7 = 1_354_953_782L), null))
    }

    // endregion
    // region Never in a save

    @Test
    fun theBadgesAreTheDevicesOwn_neverASaves() {
        val preferences = StringsAndWiringTestSources.source("AppPreferences.kt")
        for (key in listOf("KEY_OPENING_EVENT ", "KEY_OPENING_EVENT_DAMAGED", "KEY_OPENING_EVENT_TOLD")) {
            assertTrue(key, "const val $key" in preferences)
        }
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue("OpeningFestival(miniMapPrefs?.openingEvent ?: InMemoryOpeningEventStore())" in screen)
        for (file in File(StringsAndWiringTestSources.mainDir(), "kotlin").walkTopDown().filter { it.name.startsWith("Save") || it.name == "GameSession.kt" }) {
            val source = file.readText()
            for (name in listOf("OpeningEventStore", "OpeningEventRecords", "OpeningFestival")) assertFalse("${file.name}: $name", name in source)
        }
    }

    @Test
    fun aStaleOpeningShowExpiresAfterTheFestivalEnds() {
        var now = at("2027-01-31T23:59:00")
        val festival = OpeningFestival(InMemoryOpeningEventStore(), now = { now }, zone = { taipei })
        festival.look(OpeningFacts(hasLineOnTime = true))
        now = at("2027-02-01T00:00:00")
        assertFalse("stale firework request must not fire after Jan 31", festival.show.take())
        now = at("2027-01-15T12:00:00")
        assertFalse("expired request was cleared", festival.show.take())
    }

    // endregion
}

package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** Decision 1283: the paused lines' file beside a save, and the follow and region readers. */
class Phase5ABridgeTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private fun save(repo: SaveSlotRepository, autosave: Boolean, payload: String, suspended: ByteArray?) =
        repo.saveSlot(
            name = if (autosave) "Autosave" else "Slot",
            isAutosave = autosave,
            bytes = payload.toByteArray(Charsets.UTF_8),
            dayNumber = 1,
            balanceCents = 0L,
            lineCount = 1,
            stationCount = 2,
            trainCount = 3,
            suspendedLines = suspended,
        )

    @Test
    fun pausedLinesFile_isWrittenReadAndDeletedWithItsSave() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        val sidecar = "{\"format\":1,\"lines\":[{\"line\":1}],\"save\":\"0123456789abcdef:42\"}".toByteArray(Charsets.UTF_8)
        val slot = save(repo, autosave = false, payload = "{\"saveVersion\":128}", suspended = sidecar)

        assertArrayEquals(sidecar, repo.readSuspendedLines(slot.id))
        // The paused lines' file is not a save of its own, and no temporary file is left.
        assertEquals(listOf(slot.id), repo.listSlots().map { it.id })
        val names = File(root, "saves").list()!!.toSet()
        assertTrue(names.contains("${slot.id}.suspended.json"))
        assertFalse(names.any { it.endsWith(".tmp") })

        assertTrue(repo.deleteSlot(slot.id))
        assertNull(repo.readSuspendedLines(slot.id))
        assertTrue(File(root, "saves").list()!!.isEmpty())
    }

    @Test
    fun pausedLinesFile_skipsEmptyLinesPayloadAndDeletesStaleSidecar() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        val emptySidecar = "{\"format\":1,\"lines\":[],\"save\":\"0123456789abcdef:42\"}".toByteArray(Charsets.UTF_8)
        val manual = save(repo, autosave = false, payload = "{\"saveVersion\":128}", suspended = emptySidecar)
        assertNull(repo.readSuspendedLines(manual.id))
        val manualNames = File(root, "saves").list()!!.toSet()
        assertFalse(manualNames.contains("${manual.id}.suspended.json"))

        val nonEmptySidecar = "{\"format\":1,\"lines\":[{\"line\":1}],\"save\":\"0123456789abcdef:42\"}".toByteArray(Charsets.UTF_8)
        val firstAuto = save(repo, autosave = true, payload = "{\"tag\":1}", suspended = nonEmptySidecar)
        assertArrayEquals(nonEmptySidecar, repo.readSuspendedLines(firstAuto.id))

        val secondAuto = save(repo, autosave = true, payload = "{\"tag\":2}", suspended = emptySidecar)
        assertEquals(firstAuto.id, secondAuto.id)
        assertNull(repo.readSuspendedLines(secondAuto.id))
        assertFalse(File(root, "saves").list()!!.contains("${secondAuto.id}.suspended.json"))
    }

    @Test
    fun followedTrainTracker_dropsStaleSnapshotAfterStopOrSwitch() {
        val tracker = FollowedTrainTracker()
        val train7 = TrainFollowState(
            trainId = 7L,
            sceneX = 1.0,
            sceneY = 2.0,
            sceneZ = 3.0,
            yawRadians = 0.5,
            bearingDegrees = 90.0,
            speedKmh = 60.0,
            state = 1,
            lineIndex = 0,
            currentStationIndex = 1,
            nextStationIndex = 2,
            nextArrivalSeconds = 3600L,
            latenessSeconds = 0L,
            cars = 4,
            carPitchMetres = 20.0,
            isWaitingAtStation = false,
        )
        val train8 = train7.copy(trainId = 8L, speedKmh = 72.0)

        // Start following train 7, capture id in flight, then stop before publish.
        tracker.followTrain(7L)
        val inFlightId = tracker.followedTrainId!!
        tracker.followTrain(null)
        assertNull(tracker.followedTrainId)
        assertNull(tracker.followedTrain.value)
        assertFalse(tracker.publishIfMatching(inFlightId, train7))
        assertNull(tracker.followedTrain.value)

        // Active follow publishes matching snapshot, drops stale snapshot after switch.
        tracker.followTrain(7L)
        assertTrue(tracker.publishIfMatching(7L, train7))
        assertEquals(train7, tracker.followedTrain.value)

        tracker.followTrain(8L)
        assertFalse(tracker.publishIfMatching(7L, train7.copy(speedKmh = 65.0)))
        assertEquals(train7, tracker.followedTrain.value)
        assertTrue(tracker.publishIfMatching(8L, train8))
        assertEquals(train8, tracker.followedTrain.value)
    }

    @Test
    fun pausedLinesFile_ofAnEarlierAutosaveIsRemovedWhenTheNextHasNone() {
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        val first = save(repo, autosave = true, payload = "{\"tag\":1}", suspended = "{\"format\":1}".toByteArray())
        assertTrue(repo.readSuspendedLines(first.id) != null)
        val second = save(repo, autosave = true, payload = "{\"tag\":2}", suspended = null)
        assertEquals(first.id, second.id)
        assertNull(repo.readSuspendedLines(second.id))
        val third = save(repo, autosave = true, payload = "{\"tag\":3}", suspended = ByteArray(0))
        assertNull(repo.readSuspendedLines(third.id))
    }

    @Test
    fun pausedLinesFile_refusesPathsOutsideTheSaves() {
        val repo = SaveSlotRepository(tempDir.newFolder("files"))
        assertNull(repo.readSuspendedLines("../escape"))
        assertNull(repo.readSuspendedLines(""))
        assertNull(repo.readSuspendedLines("slot_missing"))
    }

    @Test
    fun trainFollowState_readsEveryField() {
        val fields = doubleArrayOf(
            7.0, 12.5, 3.25, -40.0, 1.5, 270.0, 82.4, 3.0,
            2.0, 5.0, 6.0, 61_200.0, 90.0, 6.0, 19.5, 0.0,
        )
        val state = TrainFollowState.fromFields(fields, GameCoreNative.TRAIN_FOLLOW_STRIDE)!!
        assertEquals(7L, state.trainId)
        assertEquals(12.5, state.sceneX, 0.0)
        assertEquals(3.25, state.sceneY, 0.0)
        assertEquals(-40.0, state.sceneZ, 0.0)
        assertEquals(1.5, state.yawRadians, 0.0)
        assertEquals(270.0, state.bearingDegrees, 0.0)
        assertEquals(82.4, state.speedKmh, 0.0)
        assertTrue(state.isTravelling)
        assertTrue(state.isDeadheading)
        assertEquals(2, state.lineIndex)
        assertEquals(5, state.currentStationIndex)
        assertEquals(6, state.nextStationIndex)
        assertEquals(61_200L, state.nextArrivalSeconds)
        assertEquals(90L, state.latenessSeconds)
        assertEquals(6, state.cars)
        assertEquals(19.5, state.carPitchMetres, 0.0)
        assertFalse(state.isWaitingAtStation)
        assertEquals(3L, state.minutesToNextStation(61_000L))
        assertEquals(0L, state.minutesToNextStation(62_000L))
        assertNull(state.copy(nextArrivalSeconds = -1L).minutesToNextStation(0L))
    }

    @Test
    fun trainFollowState_isNullUnlessEveryFieldWasWritten() {
        val fields = DoubleArray(GameCoreNative.TRAIN_FOLLOW_STRIDE)
        assertNull(TrainFollowState.fromFields(fields, 0))
        assertNull(TrainFollowState.fromFields(fields, GameCoreNative.TRAIN_FOLLOW_STRIDE - 1))
        assertNull(TrainFollowState.fromFields(DoubleArray(4), 4))
    }

    /** Decision 1980: a followed train's fields with [turnouts] as the last. */
    private fun followFields(turnouts: Double) =
        DoubleArray(GameCoreNative.TRAIN_FOLLOW_COUNTED_STRIDE) { if (it == 0) 7.0 else 1.0 }.also { it[16] = turnouts }

    @Test
    fun trainFollowState_readsTheTurnoutsCrossed() {
        val counted = GameCoreNative.TRAIN_FOLLOW_COUNTED_STRIDE
        assertEquals(0, TrainFollowState.fromFields(followFields(0.0), counted)!!.turnoutsCrossed)
        val state = TrainFollowState.fromFields(followFields(12.0), counted)!!
        assertEquals(12, state.turnoutsCrossed)
        // The fields before it stay where they were.
        assertEquals(7L, state.trainId)
        assertTrue(state.isWaitingAtStation)
        assertEquals(Int.MAX_VALUE, TrainFollowState.fromFields(followFields(Int.MAX_VALUE.toDouble()), counted)!!.turnoutsCrossed)
    }

    @Test
    fun trainFollowState_hasNoTurnoutsWhenTheyWereNotWritten() {
        val stride = GameCoreNative.TRAIN_FOLLOW_STRIDE
        // The shorter answer, in a buffer of its own length and in a longer one with an old count left in it.
        assertEquals(0, TrainFollowState.fromFields(DoubleArray(stride), stride)!!.turnoutsCrossed)
        assertEquals(0, TrainFollowState.fromFields(followFields(9.0), stride)!!.turnoutsCrossed)
    }

    @Test
    fun trainFollowState_takesNoTurnoutsFromWhatIsNoCount() {
        for (wrong in listOf(-1.0, -0.5, Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, 1e12)) {
            val state = TrainFollowState.fromFields(followFields(wrong), GameCoreNative.TRAIN_FOLLOW_COUNTED_STRIDE)!!
            assertEquals("$wrong", 0, state.turnoutsCrossed)
            assertEquals(7L, state.trainId)
        }
    }

    @Test
    fun theStridesAreTheHeadersOwn() {
        val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
        assertTrue(header.contains("#define RG_TRAIN_FOLLOW_STRIDE ${GameCoreNative.TRAIN_FOLLOW_STRIDE}\n"))
        assertTrue(header.contains("#define RG_TRAIN_FOLLOW_COUNTED_STRIDE ${GameCoreNative.TRAIN_FOLLOW_COUNTED_STRIDE}\n"))
    }

    @Test
    fun onlyTheFollowedTrainIsCounted() {
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        // One buffer with room for the count, read for the followed train and to end its count.
        assertEquals(1, Regex("TRAIN_FOLLOW_COUNTED_STRIDE").findAll(session).count())
        assertTrue(session.contains("val followBuf = DoubleArray(GameCoreNative.TRAIN_FOLLOW_COUNTED_STRIDE)"))
        assertTrue(session.contains("GameCoreNative.trainFollow(ctx.world, id, followBuf)"))
        assertTrue(session.contains("GameCoreNative.trainFollow(ctx.world, GameCoreNative.NO_TRAIN, followBuf)"))
        assertEquals(2, Regex("trainFollow\\([^)]*, followBuf\\)").findAll(session).count())
    }

    @Test
    fun worldRegionInfo_namesAKnownRegionOnly() {
        val kansai = WorldRegionInfo.from(
            longArrayOf(1, 1, 1, 4_194_304, 4_194_304, 349_750_000, 1_357_300_000, 3, 3),
            "jp-kansai".toByteArray(Charsets.UTF_8),
        )!!
        assertEquals("jp-kansai", kansai.regionId)
        assertTrue(kansai.isJapan)
        assertTrue(kansai.isOpenForGameplay)
        assertEquals(349_750_000L, kansai.anchorLatitudeE7)
        assertEquals(3, kansai.portalCount)
        val blank = WorldRegionInfo.from(LongArray(GameCoreNative.REGION_INFO_STRIDE), ByteArray(0))!!
        assertNull(blank.regionId)
        assertNull(WorldRegionInfo.from(LongArray(3), ByteArray(0)))
    }

    @Test
    fun regionPortalInfo_splitsItsNames() {
        val names = "portal-sanyo-kansai".toByteArray(Charsets.UTF_8) + byteArrayOf(0) + "jp-sanyo".toByteArray(Charsets.UTF_8)
        val portal = RegionPortalInfo.from(doubleArrayOf(34.69, 135.15, -50_000.0, 1_200.0, 260.0, 275.0, 1.0, 0.0), names)!!
        assertEquals("portal-sanyo-kansai", portal.portalId)
        assertEquals("jp-sanyo", portal.toRegionId)
        assertEquals(260.0, portal.headingLeavingDegrees, 0.0)
        assertTrue(portal.inTunnel)
        assertFalse(portal.onMap)
        assertNull(RegionPortalInfo.from(DoubleArray(GameCoreNative.REGION_PORTAL_STRIDE), null))
        assertNull(RegionPortalInfo.from(DoubleArray(GameCoreNative.REGION_PORTAL_STRIDE), "no-split".toByteArray()))
    }
}

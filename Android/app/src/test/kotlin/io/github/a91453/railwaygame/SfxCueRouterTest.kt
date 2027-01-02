package io.github.a91453.railwaygame

import android.content.Context
import android.content.ContextWrapper
import android.content.SharedPreferences
import android.media.AudioManager
import io.github.a91453.railwaygame.ManualDriveController.Doors
import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Outcome
import io.github.a91453.railwaygame.ManualDriveEngine.Protection
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import io.github.a91453.railwaygame.ManualDriveEngine.Result
import io.github.a91453.railwaygame.ManualDriveEngine.Slip
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.lang.reflect.Proxy
import java.nio.ByteBuffer
import java.nio.ByteOrder
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Decision 2478: Android 1.0 Wave 1 SFX packaging integrity, pure Kotlin routing /
 * debounce / concurrency planning, AudioEngine & AppPreferencesStore integration,
 * trilingual audio settings strings, and ECC bug-fix regression guards.
 */
class SfxCueRouterTest {
    private val appDir: File
        get() = requireNotNull(StringsAndWiringTestSources.mainDir().absoluteFile.parentFile?.parentFile)

    private class FakeFocus(val changed: (Int) -> Unit) : MusicFocusSource {
        var answer = MusicFocus.HELD
        override fun request(use: FocusUse): MusicFocus = answer
        override fun abandon() = Unit
    }

    private class FakeMusicOutput : MusicOutput {
        override fun play() = Unit
        override fun pause() = Unit
        override fun setGain(gain: Float) = Unit
        override fun release() = Unit
    }

    private class FakeSfxOutput : SfxOutput {
        val played = mutableListOf<Pair<GameSfxCue, Float>>()
        var stopAllCount = 0
        var releaseCount = 0

        override fun play(cue: GameSfxCue, gain: Float) {
            played += cue to gain
        }

        override fun stopAll() {
            stopAllCount += 1
        }

        override fun release() {
            releaseCount += 1
        }
    }

    private fun line(
        index: Int = 0,
        name: String = "TRA Local",
        code: String = "TRA",
        isHighSpeed: Boolean = false,
        isFreight: Boolean = false,
    ) = LineSummary(
        index = index,
        id = index.toLong() + 1L,
        name = name,
        code = code,
        colorRgb = 0x2266AA,
        isRing = false,
        isFreight = isFreight,
        isHighSpeed = isHighSpeed,
        hasRuns = true,
        isOpenNow = true,
        stopCount = 6,
        assignedTrains = 2,
        activeTrains = 2,
        lateTrains = 0,
        maxLatenessSeconds = 0L,
        headwayMinutes = 10L,
        currentRiders = 120L,
        waitingAlongLine = 40L,
        todayBoardings = 500L,
        todayRevenueCents = 100_000L,
        todayCostCents = 50_000L,
        yesterdayBoardings = 480L,
        yesterdayRevenueCents = 96_000L,
        yesterdayCostCents = 50_000L,
        recordedPunctualityPermille = 980L,
        runCount = 24,
        serviceLevel = ServiceLevelKind.PEAK,
    )

    private fun follow(
        trainId: Long = 7L,
        lineIndex: Int = 0,
        isWaiting: Boolean = false,
        isTravelling: Boolean = !isWaiting,
        nextStationIndex: Int = 2,
        nextArrivalSeconds: Long = 100L,
        cars: Int = 4,
    ) = TrainFollowState(
        trainId = trainId,
        sceneX = 0.0,
        sceneY = 0.0,
        sceneZ = 0.0,
        yawRadians = 0.0,
        bearingDegrees = 0.0,
        speedKmh = if (isWaiting) 0.0 else 65.0,
        state = if (isTravelling) 1 else 0,
        lineIndex = lineIndex,
        currentStationIndex = 1,
        nextStationIndex = nextStationIndex,
        nextArrivalSeconds = nextArrivalSeconds,
        latenessSeconds = 0L,
        cars = cars,
        carPitchMetres = 20.0,
        isWaitingAtStation = isWaiting,
    )

    // region Pure Kotlin & asset integrity

    @Test
    fun sfxCueRouter_isPureKotlin_withZeroAndroidOrBangBang() {
        val router = StringsAndWiringTestSources.source("SfxCueRouter.kt")
        assertFalse(
            "SfxCueRouter.kt must not import android.* or androidx.*",
            Regex("""^import\s+android[x]?\.""", RegexOption.MULTILINE).containsMatchIn(router),
        )
        for (path in listOf("SfxCueRouter.kt", "AudioEngine.kt", "ui/panels/AudioSettingsSection.kt")) {
            val text = StringsAndWiringTestSources.source(path)
            assertFalse("$path must not use !!", text.contains("!!"))
        }
    }

    @Test
    fun everyCue_existsInSingleSourceAudio_matchesGradleList_andPacksUnderSoundPoolLimit() {
        val audioDir = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/Audio")
        val packedDir = File(appDir, "build/generated/gameSfx/$SFX_ASSET_DIR")
        val gradle = File(appDir, "build.gradle.kts").readText()
        val sfxBlock = gradle.substringAfter("val sfxFiles = listOf(").substringBefore(")")
        val gradleFiles = Regex(""""([^"]+\.wav)"""").findAll(sfxBlock).map { it.groupValues[1] }.toList()

        val cueFiles = GameSfxCue.entries.map { it.fileName }
        assertEquals("duplicate fileNames in GameSfxCue", cueFiles.size, cueFiles.toSet().size)
        assertEquals("duplicate fileNames in build.gradle.kts sfxFiles", gradleFiles.size, gradleFiles.toSet().size)
        assertEquals("GameSfxCue and Gradle sfxFiles must match 1:1", cueFiles.toSet(), gradleFiles.toSet())
        assertTrue("must exclude all melody-* workshop samples", cueFiles.none { it.startsWith("melody-") })

        val packedFiles = packedDir.listFiles { f -> f.isFile && f.extension == "wav" }?.map { it.name }?.toSet().orEmpty()
        assertEquals("generated/gameSfx/audio/sfx must contain exact sfxFiles", cueFiles.toSet(), packedFiles)

        val manifest = StringsAndWiringTestSources.repositoryFile("tools/audio/manifest.json").readText()
        var totalBytes = 0L
        for (cue in GameSfxCue.entries) {
            assertTrue("baseVolume out of (0,1]: $cue", cue.baseVolume > 0f && cue.baseVolume <= 1f)
            assertTrue("minSpacingMillis must be >= 45ms: $cue", cue.minSpacingMillis >= 45L)
            val source = File(audioDir, cue.fileName)
            val packed = File(packedDir, cue.fileName)
            assertTrue("missing source WAV: ${source.path}", source.isFile)
            assertTrue("missing packed WAV: ${packed.path}", packed.isFile)
            assertEquals("packed byte size mismatch for ${cue.fileName}", source.length(), packed.length())
            // SoundPool's decoded PCM buffer limit is 1 MB; every 16-bit PCM WAV must stay comfortably under it.
            assertTrue("${cue.fileName} exceeds SoundPool 1 MB safety limit", packed.length() < 900_000L)
            val header = packed.readBytes().copyOf(44)
            assertEquals("RIFF", String(header, 0, 4, Charsets.US_ASCII))
            assertEquals("WAVE", String(header, 8, 4, Charsets.US_ASCII))
            val bitsPerSample = ByteBuffer.wrap(header, 34, 2).order(ByteOrder.LITTLE_ENDIAN).short.toInt()
            assertEquals("${cue.fileName} must be 16-bit PCM", 16, bitsPerSample)
            assertTrue("${cue.fileName} missing from tools/audio/manifest.json", manifest.contains("\"file\": \"${cue.fileName}\""))
            totalBytes += packed.length()
        }
        // Wave 1 footprint budget: ~4–6.5 MB uncompressed across all core WAV SFX.
        assertTrue("total SFX footprint too small ($totalBytes B)", totalBytes >= 4_000_000L)
        assertTrue("total SFX footprint exceeds budget ($totalBytes B)", totalBytes <= 6_500_000L)
    }

    // endregion

    // region Debounce, concurrency, clamping

    @Test
    fun router_enforcesMuteForegroundAndGainClamping() {
        var now = 1_000L
        val router = SfxCueRouter(clockMillis = { now })

        assertNull(router.plan(GameSfxCue.BUILD_DONE, sfxOn = false, sfxVolume = 0.8f, inFront = true))
        assertNull(router.plan(GameSfxCue.BUILD_DONE, sfxOn = true, sfxVolume = 0.8f, inFront = false))
        assertNull(router.plan(GameSfxCue.BUILD_DONE, sfxOn = true, sfxVolume = 0f, inFront = true))
        assertNull(router.plan(GameSfxCue.BUILD_DONE, sfxOn = true, sfxVolume = -0.5f, inFront = true))
        assertNull(router.plan(GameSfxCue.BUILD_DONE, sfxOn = true, sfxVolume = Float.NaN, inFront = true))
        assertNull(router.plan(GameSfxCue.BUILD_DONE, sfxOn = true, sfxVolume = Float.NEGATIVE_INFINITY, inFront = true))
        assertNull(router.plan(GameSfxCue.BUILD_DONE, sfxOn = true, sfxVolume = 0.8f, inFront = true, focusMultiplier = 0f))

        // Out-of-range high values clamp to 1f (baseVolume * 1f).
        val high = requireNotNull(router.plan(GameSfxCue.BUILD_DONE, sfxOn = true, sfxVolume = 3.5f, inFront = true))
        assertEquals(GameSfxCue.BUILD_DONE.baseVolume, high.gain, 1e-6f)

        now += 500L
        val inf = requireNotNull(
            router.plan(GameSfxCue.BUILD_DONE, sfxOn = true, sfxVolume = Float.POSITIVE_INFINITY, inFront = true),
        )
        assertEquals(GameSfxCue.BUILD_DONE.baseVolume, inf.gain, 1e-6f)

        // Normal mix with ducking.
        now += 500L
        val ducked = requireNotNull(
            router.plan(
                GameSfxCue.BUILD_DONE,
                sfxOn = true,
                sfxVolume = 0.5f,
                inFront = true,
                focusMultiplier = MusicState.DUCK_GAIN,
            ),
        )
        assertEquals(GameSfxCue.BUILD_DONE.baseVolume * 0.5f * MusicState.DUCK_GAIN, ducked.gain, 1e-6f)
    }

    @Test
    fun router_debouncesSameCueAndSharedSpacingGroups() {
        var now = 10_000L
        val router = SfxCueRouter(clockMillis = { now })

        // Notch click min spacing is 50 ms.
        assertNotNull(router.plan(GameSfxCue.NOTCH_CLICK, sfxOn = true, sfxVolume = 1f, inFront = true))
        now += 49L
        assertNull(router.plan(GameSfxCue.NOTCH_CLICK, sfxOn = true, sfxVolume = 1f, inFront = true))
        now += 1L
        assertNotNull(router.plan(GameSfxCue.NOTCH_CLICK, sfxOn = true, sfxVolume = 1f, inFront = true))

        // Shared spacing group: STATION_CHIME and CHIME_METRO share ARRIVAL_CHIME (500 ms).
        now += 5_000L
        assertNotNull(router.plan(GameSfxCue.STATION_CHIME, sfxOn = true, sfxVolume = 1f, inFront = true))
        now += 300L
        assertNull(router.plan(GameSfxCue.CHIME_METRO, sfxOn = true, sfxVolume = 1f, inFront = true))
        // Also blocked by CHIME maxConcurrent = 1 until STATION_CHIME's 2200 ms window ends.
        now += 1_899L
        assertNull(router.plan(GameSfxCue.CHIME_METRO, sfxOn = true, sfxVolume = 1f, inFront = true))
        now += 1L
        assertNotNull(router.plan(GameSfxCue.CHIME_METRO, sfxOn = true, sfxVolume = 1f, inFront = true))

        // Distinct spacing groups in CAB_CONTROL allow simultaneous notch click + air brake.
        now += 5_000L
        assertNotNull(router.plan(GameSfxCue.NOTCH_CLICK, sfxOn = true, sfxVolume = 1f, inFront = true))
        assertNotNull(router.plan(GameSfxCue.AIR_BRAKE, sfxOn = true, sfxVolume = 1f, inFront = true))
    }

    @Test
    fun router_enforcesPerGroupAndGlobalConcurrencyCaps() {
        var now = 1_000L
        val router = SfxCueRouter(clockMillis = { now }, maxGlobalConcurrent = 3)

        // FANFARE allows at most 2 concurrent voices.
        assertNotNull(router.plan(GameSfxCue.LINE_ACQUIRED, sfxOn = true, sfxVolume = 1f, inFront = true))
        assertNotNull(router.plan(GameSfxCue.GOAL_MET, sfxOn = true, sfxVolume = 1f, inFront = true))
        assertNull("3rd concurrent fanfare must be capped", router.plan(GameSfxCue.NEW_TRAIN, sfxOn = true, sfxVolume = 1f, inFront = true))

        // 3rd global voice from another group succeeds, 4th global voice is capped.
        assertNotNull(router.plan(GameSfxCue.COINS, sfxOn = true, sfxVolume = 1f, inFront = true))
        assertNull("4th global concurrent stream must be capped", router.plan(GameSfxCue.WHOOSH, sfxOn = true, sfxVolume = 1f, inFront = true))

        // Clearing active streams releases voice slots immediately.
        router.clearActiveStreams()
        assertNotNull(router.plan(GameSfxCue.WHOOSH, sfxOn = true, sfxVolume = 1f, inFront = true))
    }

    // endregion

    // region Event mappers

    @Test
    fun manualDrive_notchDoorsAndPhaseTransitions_mapOneToOne() {
        assertEquals(emptyList<GameSfxCue>(), SfxCueRouter.cuesForNotchChange(Notch.NEUTRAL, Notch.NEUTRAL))
        assertEquals(listOf(GameSfxCue.NOTCH_CLICK), SfxCueRouter.cuesForNotchChange(Notch.NEUTRAL, Notch(1)))
        assertEquals(
            listOf(GameSfxCue.NOTCH_CLICK, GameSfxCue.AIR_BRAKE),
            SfxCueRouter.cuesForNotchChange(Notch.NEUTRAL, Notch(-1)),
        )
        assertEquals(
            listOf(GameSfxCue.NOTCH_CLICK, GameSfxCue.AIR_BRAKE),
            SfxCueRouter.cuesForNotchChange(Notch(-2), Notch.EMERGENCY),
        )
        assertEquals(
            listOf(GameSfxCue.NOTCH_CLICK, GameSfxCue.BRAKE_RELEASE),
            SfxCueRouter.cuesForNotchChange(Notch(-3), Notch(-1)),
        )
        assertEquals(
            listOf(GameSfxCue.NOTCH_CLICK, GameSfxCue.BRAKE_RELEASE),
            SfxCueRouter.cuesForNotchChange(Notch(-1), Notch.NEUTRAL),
        )

        assertEquals(GameSfxCue.DOOR_LOCK, SfxCueRouter.cueForManualDriveDoors(Doors.OPEN, Doors.CLOSED))
        assertNull(SfxCueRouter.cueForManualDriveDoors(Doors.CLOSED, Doors.OPEN))
        assertNull(SfxCueRouter.cueForManualDriveDoors(Doors.NONE, Doors.CLOSED))

        val driving = Reading.WAITING.copy(phase = Reading.Phase.DRIVING, speed = 40)
        assertEquals(GameSfxCue.DOOR_LOCK, SfxCueRouter.cueForManualDriveTransition(Reading.WAITING, driving))
        val atspBraking = driving.copy(protection = Reading.Caution(Protection.Cause.LIMIT, 50, isBraking = true))
        assertEquals(GameSfxCue.WARNING, SfxCueRouter.cueForManualDriveTransition(driving, atspBraking))
        assertNull(SfxCueRouter.cueForManualDriveTransition(atspBraking, atspBraking))
        val slipping = driving.copy(slip = Slip.Kind.SPIN)
        assertEquals(GameSfxCue.WARNING, SfxCueRouter.cueForManualDriveTransition(driving, slipping))

        val stopped = driving.copy(
            phase = Reading.Phase.OVER,
            result = Result.create(Outcome.STOPPED, 0.2, 0.0, 0.0, usedEmergency = false),
        )
        val passed = driving.copy(
            phase = Reading.Phase.OVER,
            result = Result.create(Outcome.PASSED, 60.0, 0.0, 0.0, usedEmergency = false),
        )
        assertEquals(GameSfxCue.GOAL_MET, SfxCueRouter.cueForManualDriveTransition(driving, stopped))
        assertNull(SfxCueRouter.cueForManualDriveTransition(stopped, stopped))
        assertEquals(GameSfxCue.WARNING, SfxCueRouter.cueForManualDriveTransition(driving, passed))
    }

    @Test
    fun feedbackAndRealLines_mapEveryInteractionKindCleanly() {
        for (kind in FeedbackKind.entries) {
            val cue = SfxCueRouter.cueForFeedback(InteractiveActionFeedback(kind, FeedbackTone.SUCCESS, numericValue = 1))
            assertNotNull("FeedbackKind.$kind must map to a cue", cue)
        }
        assertEquals(
            GameSfxCue.LINE_OPENED,
            SfxCueRouter.cueForFeedback(InteractiveActionFeedback(FeedbackKind.LINE_BUILT, FeedbackTone.SUCCESS)),
        )
        assertEquals(
            GameSfxCue.NEW_TRAIN,
            SfxCueRouter.cueForFeedback(InteractiveActionFeedback(FeedbackKind.DISPATCH_TRAIN_ADDED, FeedbackTone.SUCCESS)),
        )
        assertEquals(
            GameSfxCue.COINS,
            SfxCueRouter.cueForFeedback(InteractiveActionFeedback(FeedbackKind.DISPATCH_TRAIN_REMOVED, FeedbackTone.SUCCESS)),
        )
        assertEquals(
            GameSfxCue.BUILD_DONE,
            SfxCueRouter.cueForFeedback(InteractiveActionFeedback(FeedbackKind.COMMERCE_BUILT, FeedbackTone.SUCCESS, numericValue = 2)),
        )
        assertEquals(
            GameSfxCue.WORKS_HEAVY_PLACE,
            SfxCueRouter.cueForFeedback(InteractiveActionFeedback(FeedbackKind.COMMERCE_BUILT, FeedbackTone.SUCCESS, numericValue = 3)),
        )
        // Decision 2515: the number is how many can now wait.
        assertEquals(
            GameSfxCue.BUILD_DONE,
            SfxCueRouter.cueForFeedback(InteractiveActionFeedback(FeedbackKind.EXPANSION_BUILT, FeedbackTone.SUCCESS, numericValue = 8_000)),
        )
        assertEquals(
            GameSfxCue.WORKS_HEAVY_PLACE,
            SfxCueRouter.cueForFeedback(InteractiveActionFeedback(FeedbackKind.EXPANSION_BUILT, FeedbackTone.SUCCESS, numericValue = 16_000)),
        )
        assertEquals(
            GameSfxCue.WORKS_DEMOLISH,
            SfxCueRouter.cueForFeedback(InteractiveActionFeedback(FeedbackKind.COMMERCE_DEMOLISHED, FeedbackTone.SUCCESS)),
        )
        assertEquals(
            GameSfxCue.WORKS_DISMANTLE,
            SfxCueRouter.cueForFeedback(InteractiveActionFeedback(FeedbackKind.SAVE_DELETED, FeedbackTone.SUCCESS)),
        )
        assertEquals(
            GameSfxCue.REFUSED,
            SfxCueRouter.cueForFeedback(InteractiveActionFeedback(FeedbackKind.LINE_INSUFFICIENT_FUNDS, FeedbackTone.ERROR)),
        )

        val empty = RealLineDesk.State()
        val acquired = RealLineAcquisitionText.Acquired(
            line = GameWorldEngine.LineID(1L),
            name = "板南線",
            color = null,
            from = "南港展覽館",
            to = "頂埔",
            stations = 23,
            metres = 28_000L,
            trains = 12,
            weekdayTrains = 12,
            startsToday = true,
            ring = false,
        )
        assertNull(SfxCueRouter.cueForRealLineTransition(null, empty.copy(acquired = acquired)))
        assertEquals(
            GameSfxCue.LINE_ACQUIRED,
            SfxCueRouter.cueForRealLineTransition(empty, empty.copy(acquired = acquired)),
        )
        assertNull(SfxCueRouter.cueForRealLineTransition(empty.copy(acquired = acquired), empty.copy(acquired = acquired)))
        val refusedCard = RealLineDesk.Card(bundle = emptyList(), refusal = RealLineHandover.Refusal.SAVE_NOT_KEPT)
        assertEquals(GameSfxCue.REFUSED, SfxCueRouter.cueForRealLineTransition(empty, empty.copy(card = refusedCard)))
    }

    @Test
    fun followedTrain_chimesHornsAndDoorLocks_areEdgeTriggeredAndNotSpammy() {
        val metro = line(name = "台北捷運板南線", code = "BL")
        val hsr = line(name = "台灣高鐵", code = "THSR", isHighSpeed = true)
        val tourist = line(name = "阿里山森林鐵路", code = "AFR")
        val steam = line(name = "仲夏寶島蒸汽列車", code = "SL")
        val diesel = line(name = "台鐵平溪柴油線", code = "DR")
        val electric = line(name = "台鐵縱貫線", code = "TRA")

        assertEquals(GameSfxCue.HORN_METRO, SfxCueRouter.hornForLine(metro, 6))
        assertEquals(GameSfxCue.HORN_HIGH_SPEED, SfxCueRouter.hornForLine(hsr, 12))
        assertEquals(GameSfxCue.HORN_STEAM, SfxCueRouter.hornForLine(steam, 4))
        assertEquals(GameSfxCue.HORN_DIESEL, SfxCueRouter.hornForLine(diesel, 2))
        assertEquals(GameSfxCue.HORN_ELECTRIC, SfxCueRouter.hornForLine(electric, 8))

        // First observation or paused never fires.
        val moving = follow(isWaiting = false, nextArrivalSeconds = 130L)
        val waiting = follow(isWaiting = true, nextArrivalSeconds = -1L)
        assertNull(SfxCueRouter.cueForFollowedTrainTransition(null, waiting, null, 100L, Speed.X1, metro))
        assertNull(SfxCueRouter.cueForFollowedTrainTransition(moving, waiting, 100L, 101L, Speed.PAUSED, metro))

        // Arrival chimes: full at <= 60×, motif at >= 600×.
        assertEquals(GameSfxCue.CHIME_METRO, SfxCueRouter.cueForFollowedTrainTransition(moving, waiting, 100L, 101L, Speed.X60, metro))
        assertEquals(GameSfxCue.CHIME_METRO_MOTIF, SfxCueRouter.cueForFollowedTrainTransition(moving, waiting, 100L, 101L, Speed.X600, metro))
        assertEquals(GameSfxCue.CHIME_TOURIST, SfxCueRouter.cueForFollowedTrainTransition(moving, waiting, 100L, 101L, Speed.X10, tourist))
        assertEquals(GameSfxCue.CHIME_TOURIST_MOTIF, SfxCueRouter.cueForFollowedTrainTransition(moving, waiting, 100L, 101L, Speed.X600, tourist))
        assertEquals(GameSfxCue.STATION_CHIME, SfxCueRouter.cueForFollowedTrainTransition(moving, waiting, 100L, 101L, Speed.X1, electric))
        assertEquals(GameSfxCue.CHIME_LOCAL_MOTIF, SfxCueRouter.cueForFollowedTrainTransition(moving, waiting, 100L, 101L, Speed.X600, electric))

        // Departure door-lock at <= 60×, silent at 600×.
        assertEquals(GameSfxCue.DOOR_LOCK, SfxCueRouter.cueForFollowedTrainTransition(waiting, moving, 100L, 101L, Speed.X60, electric))
        assertNull(SfxCueRouter.cueForFollowedTrainTransition(waiting, moving, 100L, 101L, Speed.X600, electric))

        // 1× automatic approach horn for conventional railways only.
        val approaching = follow(isWaiting = false, nextArrivalSeconds = 120L)
        assertEquals(
            GameSfxCue.HORN_ELECTRIC,
            SfxCueRouter.cueForFollowedTrainTransition(moving, approaching, 100L, 101L, Speed.X1, electric),
        )
        assertNull("must not auto-horn above 1×", SfxCueRouter.cueForFollowedTrainTransition(moving, approaching, 100L, 101L, Speed.X10, electric))
        assertNull("metro does not auto-horn", SfxCueRouter.cueForFollowedTrainTransition(moving, approaching, 100L, 101L, Speed.X1, metro))
        assertNull("HSR does not auto-horn", SfxCueRouter.cueForFollowedTrainTransition(moving, approaching, 100L, 101L, Speed.X1, hsr))
    }

    // endregion

    // region AudioEngine & preferences integration + ECC regressions

    @Test
    fun audioEngine_sfxLifecycleFocusPreferencesAndRelease() {
        var now = 1_000L
        val sfxOut = FakeSfxOutput()
        val savedSfx = mutableListOf<MusicSettings>()
        val savedMusic = mutableListOf<MusicSettings>()
        lateinit var focus: FakeFocus

        val engine = AudioEngine(
            initial = MusicSettings(),
            save = savedMusic::add,
            output = FakeMusicOutput(),
            initialSfxSettings = MusicSettings(on = true, volume = DEFAULT_SFX_VOLUME),
            saveSfxSettings = savedSfx::add,
            sfxOutput = sfxOut,
            sfxRouter = SfxCueRouter(clockMillis = { now }),
        ) { changed -> FakeFocus(changed).also { focus = it } }

        assertEquals(MusicSettings(on = true, volume = DEFAULT_SFX_VOLUME), engine.sfxSettings.value)
        // Out of foreground: silent.
        engine.playSfx(GameSfxCue.BUILD_DONE)
        assertTrue(sfxOut.played.isEmpty())

        // Foreground: plays at baseVolume * 0.8f.
        engine.setInFront(true)
        engine.playSfx(GameSfxCue.BUILD_DONE)
        assertEquals(1, sfxOut.played.size)
        assertEquals(GameSfxCue.BUILD_DONE, sfxOut.played[0].first)
        assertEquals(GameSfxCue.BUILD_DONE.baseVolume * DEFAULT_SFX_VOLUME, sfxOut.played[0].second, 1e-6f)

        // Volume update persists and scales subsequent plays.
        now += 1_000L
        engine.setSfxVolume(0.5f)
        assertEquals(listOf(MusicSettings(on = true, volume = 0.5f)), savedSfx)
        engine.playSfx(GameSfxCue.COINS)
        assertEquals(GameSfxCue.COINS.baseVolume * 0.5f, sfxOut.played.last().second, 1e-6f)

        // Ducking scales SFX; transient loss stops active SFX and blocks playback.
        now += 1_000L
        focus.changed(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK)
        engine.playSfx(GameSfxCue.WHOOSH)
        assertEquals(GameSfxCue.WHOOSH.baseVolume * 0.5f * MusicState.DUCK_GAIN, sfxOut.played.last().second, 1e-6f)

        val stopsBeforeCall = sfxOut.stopAllCount
        focus.changed(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
        assertTrue(sfxOut.stopAllCount > stopsBeforeCall)
        now += 1_000L
        engine.playSfx(GameSfxCue.WARNING)
        assertEquals(3, sfxOut.played.size)

        focus.changed(AudioManager.AUDIOFOCUS_GAIN)
        // Muting SFX stops active streams and ignores playback.
        val stopsBeforeMute = sfxOut.stopAllCount
        engine.setSfxOn(false)
        assertEquals(stopsBeforeMute + 1, sfxOut.stopAllCount)
        now += 1_000L
        engine.playSfx(GameSfxCue.WARNING)
        assertEquals(3, sfxOut.played.size)

        // Release cleans up SFX once and ignores all later music/SFX writes (ECC bug #3 guard).
        engine.release()
        engine.release()
        assertEquals(1, sfxOut.releaseCount)
        val musicWritesBefore = savedMusic.size
        val sfxWritesBefore = savedSfx.size
        engine.setMusicOn(false)
        engine.setVolume(0.2f)
        engine.setSfxOn(true)
        engine.setSfxVolume(1f)
        now += 1_000L
        engine.playSfx(GameSfxCue.GOAL_MET)
        assertEquals(musicWritesBefore, savedMusic.size)
        assertEquals(sfxWritesBefore, savedSfx.size)
        assertEquals(3, sfxOut.played.size)
    }

    @Test
    fun appPreferencesStore_sfxRoundTrip_defaultsAndPersistence() {
        val values = LinkedHashMap<String, Any?>()
        val editor = Proxy.newProxyInstance(
            SharedPreferences.Editor::class.java.classLoader,
            arrayOf(SharedPreferences.Editor::class.java),
        ) { proxy, method, args ->
            when (method.name) {
                "putBoolean", "putFloat", "putString" -> {
                    values[args[0] as String] = args[1]
                    proxy
                }
                "remove" -> {
                    values.remove(args[0] as String)
                    proxy
                }
                "apply" -> Unit
                "commit" -> true
                else -> proxy
            }
        } as SharedPreferences.Editor
        val prefs = Proxy.newProxyInstance(
            SharedPreferences::class.java.classLoader,
            arrayOf(SharedPreferences::class.java),
        ) { _, method, args ->
            when (method.name) {
                "getBoolean" -> (values[args[0] as String] as? Boolean) ?: (args[1] as Boolean)
                "getFloat" -> (values[args[0] as String] as? Float) ?: (args[1] as Float)
                "edit" -> editor
                else -> null
            }
        } as SharedPreferences
        val fakeContext = object : ContextWrapper(null) {
            override fun getApplicationContext(): Context = this
            override fun getSharedPreferences(name: String?, mode: Int): SharedPreferences = prefs
        }

        val store = AppPreferencesStore(fakeContext)
        assertEquals(MusicSettings(on = true, volume = DEFAULT_SFX_VOLUME), store.loadSfxSettings())
        store.saveSfxSettings(MusicSettings(on = false, volume = 0.35f))
        assertEquals(MusicSettings(on = false, volume = 0.35f), store.loadSfxSettings())
        store.saveSfxSettings(MusicSettings(on = true, volume = 0.9f))
        assertEquals(MusicSettings(on = true, volume = 0.9f), store.loadSfxSettings())
    }

    @Test
    fun loopingWav_closesStreamOnMalformedHeader_andThrowsIoAfterClose() {
        var closed = false
        val badStream = object : InputStream() {
            private val delegate = ByteArrayInputStream(ByteArray(44))
            override fun read(): Int = delegate.read()
            override fun read(b: ByteArray, off: Int, len: Int): Int = delegate.read(b, off, len)
            override fun close() {
                closed = true
                delegate.close()
            }
        }
        assertThrows(IOException::class.java) { LoopingWav { badStream } }
        assertTrue("LoopingWav must close its InputStream when header parsing fails", closed)

        val validWav = ByteBuffer.allocate(44 + 8).order(ByteOrder.LITTLE_ENDIAN)
            .put("RIFF".toByteArray()).putInt(36 + 8).put("WAVEfmt ".toByteArray()).putInt(16)
            .putShort(1).putShort(2).putInt(48_000).putInt(192_000).putShort(4).putShort(16)
            .put("data".toByteArray()).putInt(8).put(ByteArray(8)).array()
        val wav = LoopingWav { ByteArrayInputStream(validWav) }
        wav.close()
        assertThrows(IOException::class.java) { wav.read(ByteArray(4)) }
    }

    // endregion

    // region Trilingual strings & UI wiring

    private fun audioStrings(folder: String): Map<String, String> {
        val file = File(StringsAndWiringTestSources.mainDir(), "res/$folder/strings_audio.xml")
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file).getElementsByTagName("string")
        return (0 until nodes.length).associate {
            nodes.item(it).attributes.getNamedItem("name").nodeValue to nodes.item(it).textContent
        }
    }

    @Test
    fun trilingualAudioStrings_andUiWiring_coverThirdSfxSliderAndGameEvents() {
        val needed = listOf("audio_sfx_title", "audio_sfx_sub", "audio_sfx_volume")
        val english = audioStrings("values")
        for (folder in listOf("values", "values-zh-rTW", "values-ja")) {
            val table = audioStrings(folder)
            assertEquals(folder, english.keys, table.keys)
            for (key in needed) {
                val value = table[key]
                assertTrue("$folder/$key missing or blank", value?.isNotBlank() == true)
                if (folder != "values") {
                    assertTrue("$folder/$key must be localized", value != english.getValue(key))
                }
            }
        }

        val settingsSection = StringsAndWiringTestSources.source("ui/panels/AudioSettingsSection.kt")
        for (key in needed) {
            assertTrue("AudioSettingsSection missing R.string.$key", settingsSection.contains("R.string.$key"))
        }
        assertTrue(settingsSection.contains("engine.sfxSettings.collectAsStateWithLifecycle()"))
        assertTrue(settingsSection.contains("engine::setSfxOn"))
        assertTrue(settingsSection.contains("engine::setSfxVolume"))

        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("GameSfxEffects("))
        assertTrue(screen.contains("SfxCueRouter.cueForFeedback("))
        assertTrue(screen.contains("SfxCueRouter.cueForRealLineTransition("))
        assertTrue(screen.contains("SfxCueRouter.cueForFollowedTrainTransition("))

        val overlay = StringsAndWiringTestSources.source("ui/components/ManualDriveOverlay.kt")
        assertTrue(overlay.contains("SfxCueRouter.cuesForNotchChange("))
        assertTrue(overlay.contains("SfxCueRouter.cueForManualDriveDoors("))
        assertTrue(overlay.contains("SfxCueRouter.cueForManualDriveTransition("))

        val sales = StringsAndWiringTestSources.source("ui/panels/RealLineSales.kt")
        assertTrue(sales.contains("LocalAudioEngine.current"))
    }

    // endregion
}

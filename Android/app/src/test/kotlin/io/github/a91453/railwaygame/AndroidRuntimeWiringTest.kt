package io.github.a91453.railwaygame

import android.media.AudioManager
import io.github.a91453.railwaygame.CabAnnouncerEngine.Announcement
import io.github.a91453.railwaygame.CabAnnouncerEngine.Key
import io.github.a91453.railwaygame.CabAnnouncerEngine.Phase
import io.github.a91453.railwaygame.CabAnnouncerEngine.Phrase
import io.github.a91453.railwaygame.CabAnnouncerEngine.Segment
import io.github.a91453.railwaygame.CabAnnouncerEngine.SpeechLanguage
import io.github.a91453.railwaygame.CabAnnouncerEngine.StationAudioContext
import io.github.a91453.railwaygame.RailDiscoveryEngine.Language
import io.github.a91453.railwaygame.RailDiscoveryEngine.Region
import io.github.a91453.railwaygame.RealTrainMotionEngine.RGB
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.PriorityQueue
import kotlin.math.abs

/**
 * Decision 2491: end-to-end JVM verification of Android's live runtime wiring for
 * [CabAnnouncerAudioPlayer] + [AudioEngine] BGM ducking + [CabAnnouncerFollowCoordinator]
 * and [UnboughtRealTrainsBridge] + [IdleFollowTargetSelector] + 2D/3D map layers.
 */
class AndroidRuntimeWiringTest {

    // region Deterministic fakes for AudioEngine & CabAnnouncerAudioPlayer

    private class FakeClock(var nowMs: Long = 10_000L) {
        fun advance(deltaMs: Long) {
            nowMs += deltaMs
        }
    }

    private class FakeScheduler(private val clock: FakeClock) : PauseScheduler {
        private data class Task(val runAtMs: Long, val seq: Long, val action: () -> Unit, var cancelled: Boolean = false) :
            Comparable<Task> {
            override fun compareTo(other: Task): Int =
                compareValuesBy(this, other, Task::runAtMs, Task::seq)
        }

        private val queue = PriorityQueue<Task>()
        private var nextSeq = 0L

        override fun schedule(delayMs: Long, action: () -> Unit): PauseScheduler.Cancellable {
            val task = Task(clock.nowMs + delayMs.coerceAtLeast(0L), nextSeq++, action)
            queue.add(task)
            return PauseScheduler.Cancellable { task.cancelled = true }
        }

        fun runUntil(targetMs: Long) {
            while (true) {
                val head = queue.peek() ?: break
                if (head.cancelled) {
                    queue.poll()
                    continue
                }
                if (head.runAtMs > targetMs) break
                queue.poll()
                clock.nowMs = head.runAtMs
                head.action()
            }
            if (targetMs > clock.nowMs) clock.nowMs = targetMs
        }

        fun pendingCount(): Int = queue.count { !it.cancelled }
    }

    private class RecordingMusicOutput : MusicOutput {
        var playing = false
        var released = false
        var lastGain = -1f
        val gainHistory = ArrayList<Float>()

        override fun play() { playing = true }
        override fun pause() { playing = false }
        override fun setGain(gain: Float) {
            lastGain = gain
            gainHistory.add(gain)
        }
        override fun release() { released = true }
    }

    private class FakeFocusSource(
        private val listener: (Int) -> Unit,
        var granted: MusicFocus = MusicFocus.HELD,
    ) : MusicFocusSource {
        override fun request(use: FocusUse): MusicFocus = granted
        override fun abandon() = Unit
        fun notifyFocus(change: Int) = listener(change)
    }

    private class RecordingSfxOutput : SfxOutput {
        val played = ArrayList<Pair<GameSfxCue, Float>>()
        var stoppedAll = 0
        var released = false

        override fun play(cue: GameSfxCue, gain: Float) { played.add(cue to gain) }
        override fun stopAll() { stoppedAll += 1 }
        override fun release() { released = true }
    }

    private class FakeClipBackend : ClipPlaybackBackend {
        val startedClips = ArrayList<CabAnnouncementClip>()
        val volumes = ArrayList<Float>()
        var failAll = false
        var failPaths: Set<String> = emptySet()
        var pauseCalls = 0
        var resumeCalls = 0
        var stopCalls = 0
        var releaseCalls = 0

        private var pendingCompleted: (() -> Unit)? = null
        private var pendingFailed: ((Throwable?) -> Unit)? = null

        override fun start(
            clip: CabAnnouncementClip,
            volume: Float,
            onCompleted: () -> Unit,
            onFailed: (Throwable?) -> Unit,
        ): Boolean {
            val assetPath = (clip as? CabAnnouncementClip.AssetAudio)?.assetPath
            if (failAll || (assetPath != null && assetPath in failPaths)) return false
            startedClips.add(clip)
            volumes.add(volume)
            pendingCompleted = onCompleted
            pendingFailed = onFailed
            return true
        }

        fun completeCurrent() {
            val cb = pendingCompleted
            pendingCompleted = null
            pendingFailed = null
            cb?.invoke()
        }

        fun failCurrentAsync() {
            val cb = pendingFailed
            pendingCompleted = null
            pendingFailed = null
            cb?.invoke(IllegalStateException("async decode failure"))
        }

        override fun pause() { pauseCalls += 1 }
        override fun resume() { resumeCalls += 1 }
        override fun stop() {
            stopCalls += 1
            pendingCompleted = null
            pendingFailed = null
        }
        override fun setVolume(volume: Float) { volumes.add(volume) }
        override fun release() {
            releaseCalls += 1
            pendingCompleted = null
            pendingFailed = null
        }
    }

    private class AudioHarness(
        musicSettings: MusicSettings = MusicSettings(on = true, volume = 1f),
        sfxSettings: MusicSettings = MusicSettings(on = true, volume = 1f),
    ) {
        val clock = FakeClock()
        val scheduler = FakeScheduler(clock)
        val musicOut = RecordingMusicOutput()
        val sfxOut = RecordingSfxOutput()
        val clipBackend = FakeClipBackend()
        lateinit var focus: FakeFocusSource
        val engine: AudioEngine
        val cabPlayer: CabAnnouncerAudioPlayer

        init {
            engine = AudioEngine(
                initial = musicSettings,
                save = {},
                output = musicOut,
                initialSfxSettings = sfxSettings,
                saveSfxSettings = {},
                sfxOutput = sfxOut,
                sfxRouter = SfxCueRouter(clockMillis = { clock.nowMs }),
            ) { listener ->
                FakeFocusSource(listener).also { focus = it }
            }
            cabPlayer = CabAnnouncerAudioPlayer(
                backend = clipBackend,
                manifestLibrary = CabAnnouncerManifestLibrary.EMPTY,
                pauseScheduler = scheduler,
                clockMs = { clock.nowMs },
                onDuckStateChanged = { engine.onCabDuckStateChanged() },
            )
            engine.bindCabAnnouncer(
                player = cabPlayer,
                clockMs = { clock.nowMs },
                rampScheduler = scheduler,
            )
        }
    }

    private fun sampleAnnouncement(trainId: Long = 101L, stopIndex: Int = 2, phase: Phase = Phase.DEPARTURE): Announcement =
        Announcement(
            key = Key(TrainID(trainId), 1L, stopIndex, phase),
            text = "下一站 台北",
            voiceLanguage = "zh-TW",
            stationName = "台北",
            isTerminus = false,
            transferLines = emptyList(),
            segments = listOf(
                Segment.Phrase(Phrase.ZH_TW_NEXT),
                Segment.Pause(350),
                Segment.Phrase(Phrase.EN_NEXT),
            ),
            speechLanguages = listOf(SpeechLanguage.ZH_TW, SpeechLanguage.EN_US),
            stationAudioContext = StationAudioContext(region = Region.TAIWAN),
        )

    private fun followState(
        trainId: Long = 7L,
        state: Int = 1,
        waiting: Boolean = false,
        currentStation: Int = 0,
        nextStation: Int = 1,
        nextArrivalSec: Long = 120L,
        speedKmh: Double = 60.0,
    ) = TrainFollowState(
        trainId = trainId,
        sceneX = 0.0,
        sceneY = 6.0,
        sceneZ = 0.0,
        yawRadians = 0.0,
        bearingDegrees = 90.0,
        speedKmh = speedKmh,
        state = state,
        lineIndex = 0,
        currentStationIndex = currentStation,
        nextStationIndex = nextStation,
        nextArrivalSeconds = nextArrivalSec,
        latenessSeconds = 0L,
        cars = 6,
        carPitchMetres = 20.0,
        isWaitingAtStation = waiting,
    )

    private fun passengerLine(name: String = "淡水信義線", code: String = "R", isFreight: Boolean = false, isHighSpeed: Boolean = false) =
        LineSummary(
            index = 0,
            id = 1L,
            name = name,
            code = code,
            colorRgb = 0xE3002C,
            isRing = false,
            isFreight = isFreight,
            isHighSpeed = isHighSpeed,
            hasRuns = true,
            isOpenNow = true,
            stopCount = 4,
            assignedTrains = 2,
            activeTrains = 2,
            lateTrains = 0,
            maxLatenessSeconds = 0L,
            headwayMinutes = 5L,
            currentRiders = 120L,
            waitingAlongLine = 20L,
            todayBoardings = 1_000L,
            todayRevenueCents = 50_000L,
            todayCostCents = 20_000L,
            yesterdayBoardings = 900L,
            yesterdayRevenueCents = 45_000L,
            yesterdayCostCents = 19_000L,
            recordedPunctualityPermille = 980L,
            runCount = 40,
            serviceLevel = ServiceLevelKind.PEAK,
        )

    private val taipeiRegion = WorldRegionInfo(
        regionId = "taiwan",
        isJapan = false,
        isOpenForGameplay = true,
        boundsWidth = 4_194_304L,
        boundsHeight = 4_194_304L,
        anchorLatitudeE7 = 250_477_700L,
        anchorLongitudeE7 = 1_215_171_000L,
        portalCount = 0,
        neighbourCount = 0,
    )

    // endregion

    // region 1. Base APK cab announcer asset packaging & budget verification

    @Test
    fun gradleCabAnnouncerAssets_bundleExact87CommonPhrasesUnderBudgetAndExclude18MbStationAudio() {
        val repoRoot = StringsAndWiringTestSources.repositoryFile(".")
        val sourceDir = File(repoRoot, "Sources/GamePresentation/Resources/CabAnnouncer")
        val generatedDir = File(repoRoot, "Android/app/build/generated/gameCabAnnouncer/CabAnnouncer")
        assertTrue("source common PA directory must exist", sourceDir.isDirectory)
        assertTrue("Gradle gameCabAnnouncer output must exist at ${generatedDir.path}", generatedDir.isDirectory)

        val expectedPaths = Phrase.entries.mapNotNull { CabAnnouncerManifest.phraseAssetPath(it) }
        assertEquals("expected exactly 87 common PA phrases across 5 languages", 87, expectedPaths.size)

        val generatedFiles = generatedDir.walkTopDown().filter { it.isFile }.toList()
        assertEquals("generated directory must contain exactly 87 files", 87, generatedFiles.size)

        var totalBytes = 0L
        for (assetPath in expectedPaths) {
            val rel = assetPath.removePrefix("CabAnnouncer/")
            val src = File(sourceDir, rel)
            val gen = File(generatedDir, rel)
            assertTrue("source file missing: $rel", src.isFile)
            assertTrue("generated asset missing: $rel", gen.isFile)
            val srcBytes = src.readBytes()
            val genBytes = gen.readBytes()
            assertArrayEquals("generated asset byte mismatch for $rel", srcBytes, genBytes)
            totalBytes += genBytes.size.toLong()
        }
        assertTrue("87 common PA phrases must stay under 1.5 MB budget (was $totalBytes B)", totalBytes < 1_500_000L)
        assertEquals("measured total bytes of 87 common phrases", 1_468_725L, totalBytes)

        // Ensure heavy 18.6 MB station audio is NOT stuffed into base APK generated assets or src tree.
        val generatedParent = requireNotNull(generatedDir.parentFile)
        assertFalse("station audio must not be packed into base APK CabAnnouncer output", File(generatedParent, "CabStations").exists())
        val androidAppSrc = File(repoRoot, "Android/app/src")
        val strayM4a = androidAppSrc.walkTopDown().filter { it.isFile && it.extension.equals("m4a", ignoreCase = true) }.toList()
        assertTrue("zero duplicate .m4a copies under Android/app/src: $strayM4a", strayM4a.isEmpty())
    }

    // endregion

    // region 2. AudioEngine + CabAnnouncerAudioPlayer BGM ducking, sliders, focus & lifecycle

    @Test
    fun audioEngine_ducksBgmSmoothlyToMinus6dBAndRecoversToFullGainOnCompletion() {
        val h = AudioHarness()
        h.engine.setInFront(true)
        assertEquals(1f, h.engine.bgmDuckGain, 1e-5f)
        assertEquals(MusicState.MUSIC_GAIN, h.musicOut.lastGain, 1e-5f)

        val result = h.engine.speakCabAnnouncement(sampleAnnouncement(trainId = 42L))
        assertEquals(PlayerEnqueueResult.STARTED, result)
        assertEquals(1, h.clipBackend.startedClips.size)

        // Halfway through 250 ms attack ramp (4 * 33 ms = 132 ms) -> strictly between 1.0 and -6 dB.
        h.scheduler.runUntil(h.clock.nowMs + 132L)
        val midAttack = h.engine.bgmDuckGain
        assertTrue("expected partial attack ducking, got $midAttack", midAttack in 0.52f..0.95f)
        assertEquals(MusicState.MUSIC_GAIN * midAttack, h.musicOut.lastGain, 1e-4f)

        // After full 250 ms attack -> settled at -6 dB (~0.50118723f) with zero idle ramp timers.
        h.scheduler.runUntil(h.clock.nowMs + 200L)
        val ducked = h.engine.bgmDuckGain
        assertEquals(BgmDuckConfig.DEFAULT_DUCKED_GAIN, ducked, 1e-3f)
        assertEquals(MusicState.MUSIC_GAIN * BgmDuckConfig.DEFAULT_DUCKED_GAIN, h.musicOut.lastGain, 1e-3f)
        assertEquals("ramp scheduler must go idle once ducking settles", 0, h.scheduler.pendingCount())

        // Complete first clip -> pause 350 ms -> complete second clip -> smooth release back to 1.0f.
        h.clipBackend.completeCurrent()
        h.scheduler.runUntil(h.clock.nowMs + 350L)
        assertEquals("second clip started after pause", 2, h.clipBackend.startedClips.size)
        h.clipBackend.completeCurrent()

        // Mid-release (500 ms recovery): halfway back toward 1.0f.
        h.scheduler.runUntil(h.clock.nowMs + 250L)
        val midRelease = h.engine.bgmDuckGain
        assertTrue("expected partial release recovery, got $midRelease", midRelease in 0.65f..0.92f)

        // After full 500 ms recovery: fully back at 1.0f and idle.
        h.scheduler.runUntil(h.clock.nowMs + 400L)
        assertEquals(1f, h.engine.bgmDuckGain, 1e-4f)
        assertEquals(MusicState.MUSIC_GAIN, h.musicOut.lastGain, 1e-4f)
        assertEquals("ramp scheduler must be idle after release", 0, h.scheduler.pendingCount())
    }

    @Test
    fun audioEngine_followTargetSwitch_interruptsSpeechAndNeverGetsStuckDucked() {
        val h = AudioHarness()
        h.engine.setInFront(true)
        assertEquals(PlayerEnqueueResult.STARTED, h.engine.speakCabAnnouncement(sampleAnnouncement(trainId = 10L)))
        h.scheduler.runUntil(h.clock.nowMs + 300L)
        assertEquals(BgmDuckConfig.DEFAULT_DUCKED_GAIN, h.engine.bgmDuckGain, 1e-3f)

        // Switching followed train interrupts speech and smoothly restores BGM to 1.0f.
        h.engine.onCabFollowTargetChanged(20L)
        assertTrue("backend stop must be called on target switch", h.clipBackend.stopCalls >= 1)
        assertFalse(h.cabPlayer.isPlaying)
        h.scheduler.runUntil(h.clock.nowMs + 600L)
        assertEquals("BGM duck gain must recover to 1.0f after target switch", 1f, h.engine.bgmDuckGain, 1e-4f)
        assertEquals(MusicState.MUSIC_GAIN, h.musicOut.lastGain, 1e-4f)
    }

    @Test
    fun audioEngine_muteZeroVolumeMissingClipsAndFocusLoss_neverStuckDuckedAndPreserveSfxWave1() {
        val h = AudioHarness()
        h.engine.setInFront(true)

        // Existing SFX Wave 1 still works independently.
        h.engine.playSfx(GameSfxCue.WHOOSH)
        assertEquals(1, h.sfxOut.played.size)
        assertEquals(GameSfxCue.WHOOSH, h.sfxOut.played.first().first)

        // Start speech then mute SFX -> speech stops & BGM restores to 1.0f.
        assertEquals(PlayerEnqueueResult.STARTED, h.engine.speakCabAnnouncement(sampleAnnouncement(trainId = 1L)))
        h.scheduler.runUntil(h.clock.nowMs + 300L)
        assertEquals(BgmDuckConfig.DEFAULT_DUCKED_GAIN, h.engine.bgmDuckGain, 1e-3f)

        h.engine.setSfxOn(false)
        assertFalse(h.cabPlayer.isPlaying)
        h.scheduler.runUntil(h.clock.nowMs + 600L)
        assertEquals("BGM must recover to 1.0f when SFX muted", 1f, h.engine.bgmDuckGain, 1e-4f)
        assertEquals(PlayerEnqueueResult.REJECTED_MUTED, h.engine.speakCabAnnouncement(sampleAnnouncement(trainId = 2L)))

        // Re-enable SFX but drag volume to 0 -> still rejected without ducking.
        h.engine.setSfxOn(true)
        h.engine.setSfxVolume(0f)
        assertEquals(PlayerEnqueueResult.REJECTED_MUTED, h.engine.speakCabAnnouncement(sampleAnnouncement(trainId = 3L)))
        assertEquals(1f, h.engine.bgmDuckGain, 1e-4f)

        // Restore SFX volume, simulate missing audio files -> safe skip (350 ms pause + 500 ms release), never stuck ducked.
        h.engine.setSfxVolume(0.8f)
        h.clipBackend.failAll = true
        h.engine.speakCabAnnouncement(sampleAnnouncement(trainId = 4L))
        h.scheduler.runUntil(h.clock.nowMs + 1_000L)
        assertFalse("all-missing announcement must not stay active", h.cabPlayer.isPlaying)
        assertEquals("BGM must stay at 1.0f after missing-file skip", 1f, h.engine.bgmDuckGain, 1e-4f)

        // Transient focus loss stops announcement & recovers ducking.
        h.clipBackend.failAll = false
        assertEquals(PlayerEnqueueResult.STARTED, h.engine.speakCabAnnouncement(sampleAnnouncement(trainId = 5L)))
        h.scheduler.runUntil(h.clock.nowMs + 300L)
        h.focus.notifyFocus(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
        assertFalse("speech stops on transient focus loss", h.cabPlayer.isPlaying)
        h.scheduler.runUntil(h.clock.nowMs + 600L)
        assertEquals(1f, h.engine.bgmDuckGain, 1e-4f)
    }

    @Test
    fun audioEngine_pauseResumeAndRelease_preserveClipLifecycleAndCleanUpIdempotently() {
        val h = AudioHarness()
        h.engine.setInFront(true)
        assertEquals(PlayerEnqueueResult.STARTED, h.engine.speakCabAnnouncement(sampleAnnouncement(trainId = 9L)))
        h.scheduler.runUntil(h.clock.nowMs + 300L)

        // App goes background (onPause): clip pauses, ramp stops, not stopped/discarded.
        h.engine.setInFront(false)
        assertTrue(h.cabPlayer.isPaused)
        assertEquals(1, h.clipBackend.pauseCalls)
        assertFalse(h.musicOut.playing)

        // App returns foreground (onResume): clip resumes and completes cleanly.
        h.engine.setInFront(true)
        assertFalse(h.cabPlayer.isPaused)
        assertEquals(1, h.clipBackend.resumeCalls)
        assertTrue(h.musicOut.playing)

        h.clipBackend.completeCurrent()
        h.scheduler.runUntil(h.clock.nowMs + 350L)
        h.clipBackend.completeCurrent()
        h.scheduler.runUntil(h.clock.nowMs + 600L)
        assertEquals(1f, h.engine.bgmDuckGain, 1e-4f)

        // Release is idempotent and cleanly tears down cabPlayer.
        h.engine.release()
        h.engine.release()
        assertTrue(h.cabPlayer.isReleased)
        assertEquals(1, h.clipBackend.releaseCalls)
        assertEquals(1f, h.engine.bgmDuckGain, 1e-4f)
        assertEquals(PlayerEnqueueResult.REJECTED_RELEASED, h.engine.speakCabAnnouncement(sampleAnnouncement(trainId = 99L)))
    }

    // endregion

    // region 3. CabAnnouncerFollowCoordinator edge-trigger & speed/target gates

    @Test
    fun cabCoordinator_triggersDoorClosingDepartureApproachAndSilenceGatesCorrectly() {
        val coordinator = CabAnnouncerFollowCoordinator()
        val stations = listOf(
            StationPlace("台北", 121.5171, 25.0478, isDepot = false, index = 0),
            StationPlace("板橋", 121.4637, 25.0143, isDepot = false, index = 1),
            StationPlace("機廠", 121.4500, 25.0000, isDepot = true, index = 2),
        )
        val line = passengerLine()

        // 1. Waiting at station 0 (baseline): emits InterruptFollowTarget(7), no speech yet.
        val initActions = coordinator.observe(
            isFollowingTrain = true,
            isDriving = false,
            railLevelView = false,
            followed = followState(trainId = 7L, waiting = true, currentStation = 0, nextStation = 1, nextArrivalSec = 100L),
            nowGameSeconds = 0L,
            speed = Speed.X1,
            line = line,
            stations = stations,
            regionId = "taiwan",
            displayLanguage = Language.TRADITIONAL_CHINESE,
        )
        assertEquals(1, initActions.size)
        assertTrue(initActions[0] is CabAnnouncerRuntimeAction.InterruptFollowTarget)

        // 2. Departing station 0 toward station 1 at 1x -> door closing (HIGH) + departure announcement.
        val departActions = coordinator.observe(
            isFollowingTrain = true,
            isDriving = false,
            railLevelView = false,
            followed = followState(trainId = 7L, waiting = false, currentStation = 0, nextStation = 1, nextArrivalSec = 100L),
            nowGameSeconds = 10L,
            speed = Speed.X1,
            line = line,
            stations = stations,
            regionId = "taiwan",
            displayLanguage = Language.TRADITIONAL_CHINESE,
        )
        assertTrue("expected HIGH priority door closing safety prompt", departActions.any { it is CabAnnouncerRuntimeAction.PlaySafetyAnnouncement && it.priority == CabAnnouncementPriority.HIGH })
        val depSpeak = departActions.filterIsInstance<CabAnnouncerRuntimeAction.SpeakAnnouncement>().firstOrNull()
        assertNotNull("expected DEPARTURE announcement", depSpeak)
        assertEquals(Phase.DEPARTURE, depSpeak?.announcement?.key?.phase)
        assertEquals("板橋", depSpeak?.announcement?.stationName)

        // 3. Repeated tick far from approach window -> deduplicated (no actions).
        val midActions = coordinator.observe(
            isFollowingTrain = true,
            isDriving = false,
            railLevelView = false,
            followed = followState(trainId = 7L, waiting = false, currentStation = 0, nextStation = 1, nextArrivalSec = 100L),
            nowGameSeconds = 50L,
            speed = Speed.X1,
            line = line,
            stations = stations,
            regionId = "taiwan",
            displayLanguage = Language.TRADITIONAL_CHINESE,
        )
        assertTrue(midActions.isEmpty())

        // 4. Crossing 25 s approach window -> APPROACHING announcement.
        val approachActions = coordinator.observe(
            isFollowingTrain = true,
            isDriving = false,
            railLevelView = false,
            followed = followState(trainId = 7L, waiting = false, currentStation = 0, nextStation = 1, nextArrivalSec = 100L),
            nowGameSeconds = 80L,
            speed = Speed.X1,
            line = line,
            stations = stations,
            regionId = "taiwan",
            displayLanguage = Language.TRADITIONAL_CHINESE,
        )
        val appSpeak = approachActions.filterIsInstance<CabAnnouncerRuntimeAction.SpeakAnnouncement>().firstOrNull()
        assertNotNull("expected APPROACHING announcement", appSpeak)
        assertEquals(Phase.APPROACHING, appSpeak?.announcement?.key?.phase)

        // 5. Speeding up to 60x interrupts active announcements and stays silent.
        val fastActions = coordinator.observe(
            isFollowingTrain = true,
            isDriving = false,
            railLevelView = false,
            followed = followState(trainId = 7L, waiting = false, currentStation = 0, nextStation = 1, nextArrivalSec = 100L),
            nowGameSeconds = 82L,
            speed = Speed.X60,
            line = line,
            stations = stations,
            regionId = "taiwan",
            displayLanguage = Language.TRADITIONAL_CHINESE,
        )
        assertEquals(1, fastActions.size)
        assertTrue(fastActions[0] is CabAnnouncerRuntimeAction.InterruptFollowTarget)

        // 6. 10x compact mode speaks single-language departure only (no door closing).
        val compactActions = coordinator.observe(
            isFollowingTrain = true,
            isDriving = false,
            railLevelView = false,
            followed = followState(trainId = 8L, waiting = false, currentStation = 0, nextStation = 1, nextArrivalSec = 200L),
            nowGameSeconds = 90L,
            speed = Speed.X10,
            line = line,
            stations = stations,
            regionId = "taiwan",
            displayLanguage = Language.TRADITIONAL_CHINESE,
        )
        assertTrue(compactActions.any { it is CabAnnouncerRuntimeAction.InterruptFollowTarget })
        val compactSpeak = compactActions.filterIsInstance<CabAnnouncerRuntimeAction.SpeakAnnouncement>().firstOrNull()
        assertNotNull("10x compact should emit single-language next-stop callout", compactSpeak)
        assertEquals(1, compactSpeak?.announcement?.speechLanguages?.size)
        assertTrue("10x must not emit door-closing safety prompt", compactActions.none { it is CabAnnouncerRuntimeAction.PlaySafetyAnnouncement })

        // 7. Freight line, deadheading train, and depot target never speak.
        val freightActions = coordinator.observe(
            isFollowingTrain = true,
            isDriving = false,
            railLevelView = false,
            followed = followState(trainId = 9L, waiting = false, currentStation = 0, nextStation = 1, nextArrivalSec = 200L),
            nowGameSeconds = 95L,
            speed = Speed.X1,
            line = passengerLine(isFreight = true),
            stations = stations,
            regionId = "taiwan",
            displayLanguage = Language.TRADITIONAL_CHINESE,
        )
        assertTrue(freightActions.none { it is CabAnnouncerRuntimeAction.SpeakAnnouncement })

        val depotActions = coordinator.observe(
            isFollowingTrain = true,
            isDriving = false,
            railLevelView = false,
            followed = followState(trainId = 10L, waiting = false, currentStation = 0, nextStation = 2, nextArrivalSec = 200L),
            nowGameSeconds = 96L,
            speed = Speed.X1,
            line = line,
            stations = stations,
            regionId = "taiwan",
            displayLanguage = Language.TRADITIONAL_CHINESE,
        )
        assertTrue("depot must not trigger passenger announcement", depotActions.none { it is CabAnnouncerRuntimeAction.SpeakAnnouncement })
    }

    // endregion

    // region 4. AcquiredRealLineIdsReader & RealLineAcquisitionEngine key parity audit

    @Test
    fun acquiredRealLineIdsReader_readsDemoSaveFixtureAndMatchesRealLineAcquisitionKeyFormats() {
        val demoSave = StringsAndWiringTestSources.repositoryFile("SaveFixtures/v107-terminal-platform-wait.json").readBytes()
        val demoIds = AcquiredRealLineIdsReader.read(demoSave)
        assertTrue("demo save must contain Airport MRT tymc:A", "tymc:A" in demoIds)

        // Verify railway acquisitions are read, bus acquisitions ignored, and all site/ops aliases expand.
        val syntheticSave = """
            {
              "saveVersion": 131,
              "world": {
                "acquisitions": [
                  {"kind": "railway", "realLine": "tra_sched:PINGXI", "line": 1},
                  {"kind": "railway", "realLine": "thsr_sched:THSR", "line": 2},
                  {"kind": "railway", "realLine": "hkmtr:TCL", "line": 3},
                  {"kind": "railway", "realLine": "trtc:BR", "line": 4},
                  {"kind": "railway", "realLine": "afr:AFR_ALISHAN", "line": 5},
                  {"kind": "bus", "realLine": "krtc:R", "line": 6}
                ],
                "lines": []
              }
            }
        """.trimIndent().toByteArray()
        val expanded = AcquiredRealLineIdsReader.read(syntheticSave)
        assertTrue("tra_sched:PINGXI must normalize to tra:PINGXI", "tra:PINGXI" in expanded)
        assertTrue("tra_sched:PINGXI itself must be kept", "tra_sched:PINGXI" in expanded)
        assertTrue("thsr_sched:THSR must normalize to thsr:THSR", "thsr:THSR" in expanded)
        assertTrue("hkmtr:TCL must be kept", "hkmtr:TCL" in expanded)
        assertTrue("trtc:BR must alias to mrt:BR", "mrt:BR" in expanded)
        assertTrue("afr:AFR_ALISHAN must expand to afr:AFR_MAIN", "afr:AFR_MAIN" in expanded)
        assertTrue("afr:AFR_ALISHAN must expand to afr:AFR_SHENMU", "afr:AFR_SHENMU" in expanded)
        assertFalse("bus acquisitions must NOT suppress railway ambient trains", "krtc:R" in expanded)
    }

    // endregion

    // region 5. UnboughtRealTrainsDataLoader + UnboughtRealTrainsRuntime + IdleFollow integration

    @Test
    fun unboughtRealTrainsRuntime_loadsBundledTaiwanData_hidesAcquiredLines_andSwitchesIdleFollow() {
        val realDir = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/RealRailways")
        val reader: (String) -> ByteArray? = { name -> File(realDir, name).takeIf(File::isFile)?.readBytes() }
        val data = RealRailwayData.read(taiwan = true, own = reader, installed = reader)
        val traffic = UnboughtRealTrainsDataLoader.buildTraffic(data, taipeiRegion)
        assertTrue("Taiwan bundled RealRailwayData must build real train lines", traffic.lines.isNotEmpty())
        assertTrue(
            "split 'after'/'through'/'to' keys must be excluded from traffic lines",
            traffic.lines.none { ' ' in it.line.id },
        )

        val runtime = UnboughtRealTrainsRuntime()
        assertFalse("empty runtime reports hasTraffic=false", runtime.hasTraffic)
        assertNull(
            "empty runtime step is zero-overhead no-op",
            runtime.step(
                gameSeconds = 30_600L,
                timeOfDaySeconds = 30_600.0,
                region = taipeiRegion,
                stations = emptyList(),
                idleFollowEnabled = true,
            ),
        )
        assertTrue(runtime.markers2D.value.isEmpty())
        assertTrue(runtime.consists3D.value.isEmpty())

        runtime.setTraffic(traffic)
        assertTrue(runtime.hasTraffic)

        // 08:30 AM Taipei rush hour: active 2D markers, 3D consists, and sticky idle follow.
        val snap = runtime.step(
            gameSeconds = 30_600L,
            timeOfDaySeconds = 30_600.0,
            region = taipeiRegion,
            stations = listOf(StationPlace("台北", 121.5171, 25.0478, isDepot = false, sceneX = 0f, sceneY = 6f, sceneZ = 0f, index = 0)),
            idleFollowEnabled = true,
        )
        assertNotNull(snap)
        val markers = runtime.markers2D.value
        val consists = runtime.consists3D.value
        assertTrue("rush hour must produce active 2D markers", markers.isNotEmpty())
        assertTrue("rush hour must produce active 3D consists", consists.isNotEmpty())

        // Verify all 3D consist car matrices are strictly finite right-handed (det ≈ +1) and 1..16 cars.
        for (consist in consists) {
            assertTrue("car count within DynamicConsistSizing 1..16", consist.cars.size in MIN_LIVE_CONSIST_CARS..MAX_LIVE_CONSIST_CARS)
            for (car in consist.cars) {
                val m = car.filamentMatrix
                assertEquals(16, m.size)
                assertTrue("all matrix entries finite", m.all { it.isFinite() })
                val det = m[0] * (m[5] * m[10] - m[6] * m[9]) -
                    m[4] * (m[1] * m[10] - m[2] * m[9]) +
                    m[8] * (m[1] * m[6] - m[2] * m[5])
                assertEquals("Filament matrix determinant must be +1", 1f, det, 1e-3f)
            }
        }

        // Idle follow picks a sticky target and stays locked across the next second.
        val firstPick = runtime.idleFollowSelection.value
        assertNotNull("idle follow must pick an active unbought real train", firstPick)
        assertEquals(IdleFollowSelectionReason.INITIAL_PICK, firstPick?.reason)
        val trackedLineKey = requireNotNull(firstPick).candidate.lineKey
        val trackedTrainKey = firstPick.candidate.trainKey
        assertNotNull("matched 3D consist must be published for 3D camera", runtime.idleFollowConsist.value)

        runtime.step(
            gameSeconds = 30_601L,
            timeOfDaySeconds = 30_601.0,
            region = taipeiRegion,
            stations = listOf(StationPlace("台北", 121.5171, 25.0478, isDepot = false, sceneX = 0f, sceneY = 6f, sceneZ = 0f, index = 0)),
            idleFollowEnabled = true,
        )
        assertEquals("sticky idle follow must keep same train", trackedTrainKey, runtime.idleFollowSelection.value?.candidate?.trainKey)

        // Player buys that exact real line -> disappears from BOTH 2D & 3D, idle follow switches seamlessly.
        runtime.setAcquiredRealLineIds(setOf(trackedLineKey))
        runtime.step(
            gameSeconds = 30_602L,
            timeOfDaySeconds = 30_602.0,
            region = taipeiRegion,
            stations = listOf(StationPlace("台北", 121.5171, 25.0478, isDepot = false, sceneX = 0f, sceneY = 6f, sceneZ = 0f, index = 0)),
            idleFollowEnabled = true,
        )
        assertTrue("acquired line must vanish from 2D markers", runtime.markers2D.value.none { it.lineKey == trackedLineKey })
        assertTrue("acquired line must vanish from 3D consists", runtime.consists3D.value.none { it.lineKey == trackedLineKey })
        val switchedPick = runtime.idleFollowSelection.value
        if (runtime.consists3D.value.isNotEmpty()) {
            assertNotNull("idle follow must switch to another active unbought train", switchedPick)
            assertEquals(IdleFollowSelectionReason.SWITCHED_TARGET_ACQUIRED, switchedPick?.reason)
            assertNotEquals(trackedLineKey, switchedPick?.candidate?.lineKey)
        }

        // World swap clears everything cleanly.
        runtime.resetForWorldSwap()
        assertFalse(runtime.hasTraffic)
        assertTrue(runtime.markers2D.value.isEmpty())
        assertTrue(runtime.consists3D.value.isEmpty())
        assertNull(runtime.idleFollowSelection.value)
        assertNull(runtime.idleFollowConsist.value)
    }

    // endregion

    // region 6. 2D UnboughtTrainDotsGate & 3D UnboughtConsist3DPlanner

    @Test
    fun unboughtTrainDotsGate_isZeroOverheadWhenEmptyAndClearsOnceOnTransition() {
        val gate = UnboughtTrainDotsGate()
        val src1 = Any()
        val marker = UnboughtTrain2DMarker(
            trainKey = "trtc|BL|r1",
            realTrainId = Map3DFollowEngine.RealTrainID("trtc", "BL", "r1"),
            lineKey = "trtc:BL",
            system = "trtc",
            lineId = "BL",
            lineName = "BL",
            color = RGB(0, 112, 189),
            colorRgb = 0x0070BD,
            worldX = 0.0,
            worldY = 0.0,
            latitude = 25.0478,
            longitude = 121.5171,
            headingX = 1.0,
            headingY = 0.0,
            yawRadians = 0.0,
            bearingDegrees = 90.0,
            isDwelling = false,
        )

        // Fresh source + empty list -> zero GeoJSON push.
        assertFalse(gate.isDue(src1, emptyList()))
        assertFalse(gate.isDue(src1, emptyList()))

        // Non-empty pushes once; identical list skips.
        assertTrue(gate.isDue(src1, listOf(marker)))
        assertFalse(gate.isDue(src1, listOf(marker)))

        // Transition to empty clears once, then stays silent.
        assertTrue(gate.isDue(src1, emptyList()))
        assertFalse(gate.isDue(src1, emptyList()))

        // Style reload (new source): empty still no-ops, non-empty redraws.
        val src2 = Any()
        assertFalse(gate.isDue(src2, emptyList()))
        assertTrue(gate.isDue(src2, listOf(marker)))

        assertEquals("#0070BD", formatRgbHex(0x0070BD))
        assertEquals("#000000", formatRgbHex(0))
        assertEquals("#FFFFFF", formatRgbHex(0xFFFFFF))
        val fc = unboughtTrainFeatures(listOf(marker, marker.copy(latitude = Double.NaN)))
        assertEquals("non-finite coordinate marker must be filtered", 1, fc.features()?.size)
    }

    @Test
    fun unboughtConsist3DPlanner_respectsBudgetDynamicSizingAndIdleFollowPinning() {
        assertTrue(
            "empty list must return empty immediately",
            UnboughtConsist3DPlanner.select(
                consists = emptyList(),
                idleFollowTrainKey = null,
                focusX = 0f,
                focusZ = 0f,
                maxRangeMetres = 2_000f,
                kindAvailable = { true },
            ).isEmpty(),
        )

        fun dummyConsist(key: String, x: Float, z: Float, cars: Int, hidden: Boolean = false): UnboughtTrain3DConsist {
            val mat = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, x, 6.85f, z, 1f)
            val poses = List(cars) { idx ->
                UnboughtTrain3DCarPose(
                    carIndex = idx,
                    totalCars = cars,
                    role = WornTrainModels.carAt(idx, cars, hasMiddle = true, hasTail = false),
                    carRole = if (idx == 0) CarRole.CAB_FRONT else if (idx == cars - 1) CarRole.CAB_REAR else CarRole.MIDDLE,
                    frontX = x + 10f,
                    frontY = 6.85f,
                    frontZ = z,
                    backX = x - 10f,
                    backY = 6.85f,
                    backZ = z,
                    centerX = x,
                    centerY = 6.85f,
                    centerZ = z,
                    lengthMetres = 20f,
                    yawRadians = 0f,
                    pitchRadians = 0f,
                    isFlipped = idx == cars - 1 && cars > 1,
                    tunnelImmersion = if (hidden) 1f else 0f,
                    tunnelVisibility = if (hidden) TunnelVisibility.HIDDEN else TunnelVisibility.VISIBLE,
                    filamentMatrix = mat,
                )
            }
            return UnboughtTrain3DConsist(
                trainKey = key,
                realTrainId = Map3DFollowEngine.RealTrainID("trtc", "BL", key),
                lineKey = "trtc:BL",
                system = "trtc",
                lineId = "BL",
                lineName = "BL",
                formationKey = "tymetro_1000",
                fallbackVariant = TrainModelVariant.COMMUTER,
                desiredCarCount = cars,
                color = RGB(0, 112, 189),
                colorRgb = 0x0070BD,
                stripeColorAbgr = 0xFFBD7000u,
                headX = x,
                headY = 6.85f,
                headZ = z,
                centerX = x,
                centerY = 6.85f,
                centerZ = z,
                forwardX = 1f,
                forwardY = 0f,
                forwardZ = 0f,
                yawRadians = 0f,
                bearingDegrees = 90.0,
                totalLengthMetres = cars * 20f,
                speedMps = 15f,
                isDwelling = false,
                isPushed = false,
                cars = poses,
            )
        }

        val near = dummyConsist("near", x = 100f, z = 0f, cars = 6)
        val farPinned = dummyConsist("far_pinned", x = 8_000f, z = 0f, cars = 12)
        val tunnelHidden = dummyConsist("in_tunnel", x = 50f, z = 0f, cars = 4, hidden = true)
        val outOfRange = dummyConsist("out_of_range", x = 9_000f, z = 0f, cars = 8)

        val selected = UnboughtConsist3DPlanner.select(
            consists = listOf(outOfRange, tunnelHidden, near, farPinned),
            idleFollowTrainKey = "far_pinned",
            focusX = 0f,
            focusZ = 0f,
            maxRangeMetres = 2_000f,
            kindAvailable = { it == TrainModelVariant.COMMUTER.ordinal },
        )
        assertEquals(2, selected.size)
        assertEquals("idle-follow pinned consist goes first even past range", 3, selected[0].consistIndex)
        assertEquals(12, selected[0].desiredCars)
        assertEquals("near visible consist second", 2, selected[1].consistIndex)
        assertEquals(6, selected[1].desiredCars)
        assertTrue(abs(selected[0].syntheticTrainId) > 0L)
    }

    // endregion

    // region 7. Architecture, zero-!! and source-wiring guards

    @Test
    fun runtimeWiringFiles_haveZeroBangBang_pureKotlinBridges_andCompleteSessionScreenMapWiring() {
        val androidImport = Regex("""^import\s+android[x]?\.""", RegexOption.MULTILINE)
        for (pure in listOf("CabAnnouncerRuntimeBridge.kt", "UnboughtRealTrainsRuntime.kt")) {
            val src = StringsAndWiringTestSources.source(pure)
            assertFalse("$pure must be pure Kotlin without android.* / androidx.*", androidImport.containsMatchIn(src))
            assertFalse("$pure must not use !!", src.contains("!!"))
        }
        for (wired in listOf("AudioEngine.kt", "TrainMap.kt", "FilamentMap3D.kt")) {
            val src = StringsAndWiringTestSources.source(wired)
            assertFalse("$wired must not use !!", src.contains("!!"))
        }

        val audioSrc = StringsAndWiringTestSources.source("AudioEngine.kt")
        assertTrue(audioSrc.contains("val bgmDuckGain: Float"))
        assertTrue(audioSrc.contains("CabAnnouncerAudioPlayer.create("))
        assertTrue(audioSrc.contains("fun onCabFollowTargetChanged("))

        val sessionSrc = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue(sessionSrc.contains("val acquiredRealLineIds: StateFlow<Set<String>>"))
        assertTrue(sessionSrc.contains("val unboughtTrainMarkers2D: StateFlow<List<UnboughtTrain2DMarker>>"))
        assertTrue(sessionSrc.contains("val unboughtTrainConsists3D: StateFlow<List<UnboughtTrain3DConsist>>"))
        assertTrue(sessionSrc.contains("val idleFollowConsist: StateFlow<UnboughtTrain3DConsist?>"))
        assertTrue(sessionSrc.contains("AcquiredRealLineIdsReader.read("))

        val screenSrc = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screenSrc.contains("GameCabAnnouncerEffects("))
        assertTrue(screenSrc.contains("audio?.onCabFollowTargetChanged("))
        assertTrue(screenSrc.contains("unboughtMarkersFlow = session.unboughtTrainMarkers2D"))
        assertTrue(screenSrc.contains("unboughtConsistsFlow = session.unboughtTrainConsists3D"))
        assertTrue(screenSrc.contains("idleFollowConsistFlow = session.idleFollowConsist"))

        val map2dSrc = StringsAndWiringTestSources.source("TrainMap.kt")
        assertTrue(map2dSrc.contains("unboughtMarkersFlow: StateFlow<List<UnboughtTrain2DMarker>>? = null"))
        assertTrue(map2dSrc.contains("CircleLayer(\"unbought-trains\", UNBOUGHT_TRAINS)"))
        assertTrue(map2dSrc.contains("unboughtTrainDots.isDue(source, markers)"))

        val map3dSrc = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map3dSrc.contains("unboughtConsistsFlow: StateFlow<List<UnboughtTrain3DConsist>>? = null"))
        assertTrue(map3dSrc.contains("idleFollowConsistFlow: StateFlow<UnboughtTrain3DConsist?>? = null"))
        assertTrue(map3dSrc.contains("updateUnboughtTrains(tm)"))
        assertTrue(map3dSrc.contains("dropUnboughtPool(kind)"))

        val activitySrc = StringsAndWiringTestSources.source("MainActivity.kt")
        assertTrue(activitySrc.contains("realRailwayFiles = realRailwayFiles"))
        assertTrue(activitySrc.contains("AudioEngine.create(applicationContext, prefsStore)"))
        assertTrue(activitySrc.contains("mapPacks.value.externalBasemapRoots()"))
    }

    // endregion
}

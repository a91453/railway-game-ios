package io.github.a91453.railwaygame

import android.media.AudioManager
import android.media.AudioTrack
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.EOFException
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import javax.xml.parsers.DocumentBuilderFactory
import kotlin.math.abs
import kotlin.math.log10

/** Decision 1868: when the background music plays, how its loop joins, and the file the build makes for it. */
class AudioEngineTest {
    private class Focus(val changed: (Int) -> Unit) : MusicFocusSource {
        var answer = MusicFocus.HELD
        var requests = 0
        var abandons = 0
        val uses = mutableListOf<FocusUse>()
        override fun request(use: FocusUse): MusicFocus {
            requests += 1
            uses += use
            return answer
        }
        override fun abandon() {
            abandons += 1
        }
    }

    private class Output : MusicOutput {
        var playing = false
        var level = -1f
        var releases = 0
        override fun play() {
            playing = true
        }
        override fun pause() {
            playing = false
        }
        override fun setGain(gain: Float) {
            level = gain
        }
        override fun release() {
            releases += 1
        }
    }

    private val output = Output()
    private val saved = mutableListOf<MusicSettings>()
    private lateinit var focus: Focus

    /** The music alone: the trains and the effects switched off. */
    private fun engine(settings: MusicSettings = MusicSettings()) = engine(settings, trains = OFF, effects = OFF)

    private val sfx = Sfx()
    private val train = Train()
    private var unplug: (() -> Unit)? = null

    private fun engine(music: MusicSettings, trains: MusicSettings, effects: MusicSettings) = AudioEngine(
        music, saved::add, output,
        initialTrainSounds = trains,
        trainOutput = train,
        initialSfxSettings = effects,
        sfxOutput = sfx,
        noisySource = { became ->
            unplug = became
            AutoCloseable { unplug = null }
        },
    ) { changed -> Focus(changed).also { focus = it } }

    private class Sfx : SfxOutput {
        var plays = 0
        var stops = 0
        override fun play(cue: GameSfxCue, gain: Float) {
            plays += 1
        }
        override fun stopAll() {
            stops += 1
        }
        override fun release() = Unit
    }

    private class Train : TrainSoundOutput {
        var isSounding = false
        override fun play(mix: SpeedAcousticMix) {
            isSounding = mix.volume > 0
        }
        override fun strikeBlast(blast: PassingBlast) = Unit
        override fun strikePortal(strength: Double) = Unit
        override fun strikeGap() = Unit
        override fun silence() {
            isSounding = false
        }
        override fun release() = silence()
    }

    private companion object {
        val OFF = MusicSettings(on = false)
        val ON = MusicSettings()
    }

    // region When it plays

    @Test
    fun onAFirstLaunch_itPlaysOnceTheGameIsInFront_atTheGamesOwnLevel() {
        assertEquals(MusicSettings(on = true, volume = 1f), MusicSettings())
        val engine = engine()
        assertFalse(output.playing)
        assertEquals("asks for no focus before it is in front", 0, focus.requests)
        engine.setInFront(true)
        assertTrue(output.playing)
        assertEquals(0.45f, output.level, 0f)
        assertEquals(1, focus.requests)
    }

    @Test
    fun leavingTheGame_pausesAndGivesTheFocusBack_andComingBackAsksAgain() {
        val engine = engine()
        engine.setInFront(true)
        engine.setInFront(false)
        assertFalse(output.playing)
        assertEquals(1, focus.abandons)
        engine.setInFront(false)
        assertEquals("gives it back once", 1, focus.abandons)
        engine.setInFront(true)
        assertTrue(output.playing)
        assertEquals(2, focus.requests)
    }

    @Test
    fun switchedOff_itNeverAsksForTheFocus_andTheSwitchIsKept() {
        val engine = engine(MusicSettings(on = false))
        engine.setInFront(true)
        assertFalse(output.playing)
        assertEquals(0, focus.requests)
        engine.setMusicOn(true)
        assertTrue(output.playing)
        engine.setMusicOn(false)
        assertFalse(output.playing)
        assertEquals(1, focus.abandons)
        assertEquals(listOf(MusicSettings(on = true), MusicSettings(on = false)), saved)
        assertFalse(engine.settings.value.on)
    }

    @Test
    fun theVolume_isHeldWithinItsEnds_andSilenceHoldsNoFocus() {
        val engine = engine()
        engine.setInFront(true)
        engine.setVolume(0.5f)
        assertEquals(0.225f, output.level, 1e-6f)
        engine.setVolume(7f)
        assertEquals(1f, engine.settings.value.volume, 0f)
        engine.setVolume(-1f)
        assertEquals(0f, engine.settings.value.volume, 0f)
        assertFalse(output.playing)
        assertEquals(1, focus.abandons)
        engine.setVolume(Float.NaN)
        assertEquals(1f, engine.settings.value.volume, 0f)
        assertTrue(output.playing)
        assertEquals(listOf(0.5f, 1f, 0f, 1f), saved.map { it.volume })
    }

    @Test
    fun draggingTheSlider_writesOnlyWholeSteps() {
        val engine = engine()
        for (step in 0..1_000) engine.setVolume(0.5f + step / 100_000f)
        assertEquals(listOf(0.5f, 0.51f), saved.map { it.volume })
    }

    @Test
    fun aCall_pausesTheMusic_andItsEndBringsItBack() {
        engine().setInFront(true)
        focus.changed(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
        assertFalse(output.playing)
        focus.changed(AudioManager.AUDIOFOCUS_GAIN)
        assertTrue(output.playing)
        assertEquals("the system still has the request", 1, focus.requests)
        assertEquals(0, focus.abandons)
    }

    @Test
    fun somethingShort_turnsTheMusicDown_andBackUp() {
        engine().setInFront(true)
        focus.changed(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK)
        assertTrue(output.playing)
        assertEquals(0.135f, output.level, 1e-6f)
        focus.changed(AudioManager.AUDIOFOCUS_GAIN)
        assertEquals(0.45f, output.level, 0f)
    }

    @Test
    fun anotherAppsMusic_isLeftAlone_untilThePlayerComesBackToTheGame() {
        val engine = engine()
        engine.setInFront(true)
        focus.changed(AudioManager.AUDIOFOCUS_LOSS)
        assertFalse(output.playing)
        engine.setVolume(0.8f)
        assertFalse(output.playing)
        assertEquals(1, focus.requests)
        engine.setInFront(false)
        engine.setInFront(true)
        assertTrue(output.playing)
        assertEquals(2, focus.requests)
    }

    @Test
    fun refusedTheFocus_itIsSilent_andGivenItLater_itPlays() {
        val engine = engine()
        focus.answer = MusicFocus.LOST
        engine.setInFront(true)
        assertFalse(output.playing)
        engine.setInFront(false)
        focus.answer = MusicFocus.WAITING
        engine.setInFront(true)
        assertFalse(output.playing)
        focus.changed(AudioManager.AUDIOFOCUS_GAIN)
        assertTrue(output.playing)
    }

    @Test
    fun aFocusChangeThatComesLate_startsNothing() {
        val engine = engine()
        engine.setInFront(true)
        engine.setInFront(false)
        focus.changed(AudioManager.AUDIOFOCUS_GAIN)
        assertFalse(output.playing)
        assertEquals(1, focus.requests)
    }

    @Test
    fun released_itGivesEverythingBackOnce_andStaysSilent() {
        val engine = engine()
        engine.setInFront(true)
        engine.release()
        engine.release()
        engine.setInFront(true)
        focus.changed(AudioManager.AUDIOFOCUS_GAIN)
        assertFalse(output.playing)
        assertEquals(1, output.releases)
        assertEquals(1, focus.abandons)
        assertEquals(1, focus.requests)
    }

    // endregion

    // region The trains and the effects without the music, and the headphones (decision 2615)

    private val riding = RideSound(RunningAcoustics(200, TrainAcoustics(TrainAcousticClass.HIGH_SPEED), TrackSection.TUNNEL))

    @Test
    fun withOnlyTheEffectsOrTheTrains_aCallSilencesThem_andItsEndBringsThemBack() {
        for ((trains, effects) in listOf(OFF to ON, ON to OFF, ON to ON)) {
            val engine = engine(OFF, trains, effects)
            engine.setInFront(true)
            assertEquals("asked for, without stopping the player's own music", listOf(FocusUse.EFFECTS), focus.uses)
            engine.ride(riding)
            assertEquals(trains.on, train.isSounding)
            val stops = sfx.stops
            focus.changed(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
            assertFalse(train.isSounding)
            assertTrue("what sounds is cut", sfx.stops > stops)
            val plays = sfx.plays
            engine.playSfx(GameSfxCue.COINS)
            assertEquals("nothing in a call", plays, sfx.plays)
            focus.changed(AudioManager.AUDIOFOCUS_GAIN)
            engine.playSfx(GameSfxCue.COINS)
            assertEquals(if (effects.on) plays + 1 else plays, sfx.plays)
            engine.ride(riding)
            assertEquals(trains.on, train.isSounding)
            assertFalse("the music stays off", output.playing)
            engine.setInFront(false)
            assertEquals(1, focus.abandons)
            engine.release()
        }
    }

    @Test
    fun theSystemIsAskedAnew_onlyWhenWhatPlaysChangesItsKind() {
        val engine = engine(ON, ON, ON)
        engine.setInFront(true)
        engine.setSfxOn(false)
        engine.setVolume(0.4f)
        assertEquals(listOf(FocusUse.MUSIC), focus.uses)
        engine.setMusicOn(false)
        assertEquals(listOf(FocusUse.MUSIC, FocusUse.EFFECTS), focus.uses)
        assertEquals(1, focus.abandons)
        engine.setTrainSoundsOn(false)
        assertEquals("nothing left to play", 2, focus.abandons)
        engine.setSfxOn(true)
        engine.setMusicOn(true)
        assertEquals(listOf(FocusUse.MUSIC, FocusUse.EFFECTS, FocusUse.EFFECTS, FocusUse.MUSIC), focus.uses)
        assertTrue(output.playing)
    }

    @Test
    fun theHeadphonesComeOff_everythingStopsAtOnce_untilThePlayerComesBack() {
        val engine = engine(ON, ON, ON)
        engine.setInFront(true)
        engine.ride(riding)
        assertTrue(train.isSounding)
        requireNotNull(unplug)()
        assertFalse(output.playing)
        assertFalse(train.isSounding)
        val plays = sfx.plays
        engine.playSfx(GameSfxCue.COINS)
        assertEquals(plays, sfx.plays)
        assertEquals("nothing may start it again out of the speaker", 1, focus.abandons)
        engine.ride(riding)
        assertFalse(train.isSounding)
        engine.setInFront(false)
        engine.setInFront(true)
        assertTrue(output.playing)
        engine.release()
        assertNull("no longer listened for", unplug)
    }

    // endregion

    // region A way out that breaks (decision 2615)

    /** Answers as [AudioTrack] does once the audio service is gone, from the write on that [lasts] says. */
    private class BreakingSink(private val lasts: Int, private val heard: MutableList<Byte>) : MusicSink {
        private var writes = 0
        override fun play() = Unit
        override fun pause() = Unit
        override fun setVolume(level: Float) = Unit
        override fun write(bytes: ByteArray, from: Int, size: Int): Int {
            if (writes >= lasts) return AudioTrack.ERROR_DEAD_OBJECT
            writes += 1
            val some = minOf(size, 4_800)
            synchronized(heard) { for (at in from until from + some) heard += bytes[at] }
            Thread.sleep(1)
            return some
        }
        override fun close() = Unit
    }

    private fun waitFor(what: String, isSo: () -> Boolean) {
        val until = System.nanoTime() + TimeUnit.SECONDS.toNanos(10)
        while (!isSo()) {
            assertTrue(what, System.nanoTime() < until)
            Thread.sleep(2)
        }
    }

    @Test
    fun aDeadOutput_isOpenedAgain_threeTimesAtMost_andTheNextPlayTriesAgain() {
        val opened = AtomicInteger()
        val failures = AtomicInteger()
        val music = LoopingMusicTrack(
            firstWaitMillis = 1,
            failed = { failures.incrementAndGet() },
            openSink = { _, _ -> opened.incrementAndGet(); BreakingSink(lasts = 0, heard = mutableListOf()) },
        ) { ByteArrayInputStream(wav(ByteArray(40))) }
        music.play()
        waitFor("it gives up") { failures.get() == 1 }
        assertEquals(4, opened.get())
        waitFor("the next play tries again") {
            music.play()
            failures.get() >= 2
        }
        music.release()
    }

    @Test
    fun anOutputThatDiesOnce_isHeardAgain_andTheMusicGoesOn() {
        val opened = AtomicInteger()
        val heard = mutableListOf<Byte>()
        val music = LoopingMusicTrack(
            firstWaitMillis = 1,
            failed = { throw AssertionError(it) },
            openSink = { _, _ -> BreakingSink(if (opened.incrementAndGet() == 1) 3 else Int.MAX_VALUE, heard) },
        ) { ByteArrayInputStream(wav(ByteArray(40) { it.toByte() })) }
        music.play()
        waitFor("it goes on") { opened.get() == 2 && synchronized(heard) { heard.size } > 10 * 4_800 }
        music.release()
        assertEquals("the samples go on in turn", 0, synchronized(heard) { heard.first().toInt() })
    }

    @Test
    fun eachWait_isTwiceTheOneBefore_andASecondOfSoundForgetsThem() {
        val rebuild = AudioRebuild()
        assertEquals(listOf(500L, 1_000L, 2_000L, null), List(4) { rebuild.waitAfterFailure() })
        rebuild.played(0.5)
        assertNull("half a second is not enough", rebuild.waitAfterFailure())
        rebuild.played(1.0)
        assertEquals(500L, rebuild.waitAfterFailure())
    }

    // endregion

    // region The loop

    private fun wav(pcm: ByteArray, channels: Short = 2, says: Int = pcm.size): ByteArray =
        ByteBuffer.allocate(44 + pcm.size).order(ByteOrder.LITTLE_ENDIAN)
            .put("RIFF".toByteArray()).putInt(36 + says).put("WAVEfmt ".toByteArray()).putInt(16)
            .putShort(1).putShort(channels).putInt(48_000).putInt(192_000).putShort(4).putShort(16)
            .put("data".toByteArray()).putInt(says).put(pcm).array()

    @Test
    fun theFirstSampleFollowsTheLast_inTheSameRead() {
        val pcm = ByteArray(40) { it.toByte() }
        val music = LoopingWav { ByteArrayInputStream(wav(pcm)) }
        assertEquals(48_000, music.sampleRate)
        val heard = ByteArray(28 * 10)
        val buffer = ByteArray(28)
        for (turn in 0 until 10) {
            music.read(buffer)
            buffer.copyInto(heard, turn * buffer.size)
        }
        assertArrayEquals(ByteArray(heard.size) { (it % 40).toByte() }, heard)
    }

    @Test
    fun aFileItCannotPlay_isAnIoError_whichThePlayerTakesAsSilence() {
        val pcm = ByteArray(40)
        val noData = wav(ByteArray(0))
        for (bad in listOf(ByteArray(0), wav(pcm).copyOf(20), wav(pcm, channels = 1), noData, ByteArray(100))) {
            assertThrows(IOException::class.java) { LoopingWav { ByteArrayInputStream(bad) } }
        }
        val short = LoopingWav { ByteArrayInputStream(wav(pcm, says = 80)) }
        assertThrows(EOFException::class.java) { short.read(ByteArray(80)) }
    }

    // endregion

    // region The build's file

    private val appDir: File get() = requireNotNull(StringsAndWiringTestSources.mainDir().absoluteFile.parentFile?.parentFile)

    /** A number of music-loop.caf's entry in the music tools' own manifest. */
    private fun measured(key: String): Double {
        val manifest = StringsAndWiringTestSources.repositoryFile("tools/audio/manifest.json").readText()
        val entry = manifest.substringAfter("\"file\": \"music-loop.caf\"", "").substringBefore("\"file\":")
        return Regex(""""$key":\s*(-?[\d.]+)""").find(entry)?.groupValues?.get(1)?.toDouble()
            ?: error("manifest.json gives no $key for music-loop.caf")
    }

    @Test
    fun theBuildMakesTheIosMusic_sampleForSample_withNoSeam() {
        val bytes = File(appDir, "build/generated/gameMusic/${AudioEngine.MUSIC_ASSET}").readBytes()
        LoopingWav { bytes.inputStream() }.use { assertEquals(48_000, it.sampleRate) }
        val samples = ByteBuffer.wrap(bytes, 44, bytes.size - 44).slice().order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        assertEquals(measured("frames").toInt(), samples.limit() / 2)
        var peak = 0
        var step = 0
        for (at in 0 until samples.limit()) {
            peak = maxOf(peak, abs(samples[at].toInt()))
            if (at >= 2) step = maxOf(step, abs(samples[at] - samples[at - 2]))
        }
        val seam = (0..1).maxOf { abs(samples[it] - samples[samples.limit() - 2 + it]) }
        assertEquals(measured("peakDbfs"), 20 * log10(peak / 32_768.0), 0.01)
        assertEquals(measured("largestStep"), step / 32_768.0, 0.0001)
        assertEquals(measured("loopSeam"), seam / 32_768.0, 0.0001)
    }

    @Test
    fun theConverterChecksItself() {
        val tool = StringsAndWiringTestSources.repositoryFile("Android/audio/caf_to_wav.py")
        val run = ProcessBuilder("python3", "-I", tool.path, "--selftest").redirectErrorStream(true).start()
        val said = run.inputStream.bufferedReader().readText()
        assertTrue("the converter hangs", run.waitFor(60, TimeUnit.SECONDS))
        assertEquals(said, 0, run.exitValue())
    }

    @Test
    fun theRepositoryHoldsNoSecondCopy() {
        val kinds = setOf("wav", "caf", "m4a", "mp3", "ogg", "flac", "aac")
        val sources = listOf(File(appDir, "src"), StringsAndWiringTestSources.repositoryFile("Android/audio"))
        assertEquals(emptyList<File>(), sources.flatMap { it.walkTopDown().toList() }.filter { it.extension.lowercase() in kinds })
    }

    // endregion

    // region Strings and wiring

    private fun strings(folder: String): Map<String, String> {
        val file = File(StringsAndWiringTestSources.mainDir(), "res/$folder/strings_audio.xml")
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file).getElementsByTagName("string")
        return (0 until nodes.length).associate { nodes.item(it).attributes.getNamedItem("name").nodeValue to nodes.item(it).textContent }
            .also { assertEquals("$folder names a string twice", nodes.length, it.size) }
    }

    @Test
    fun threeLanguages_nameTheSameStrings_andTheCreditIsInEach() {
        val argument = Regex("""%\d+\$[sdf]""")
        val english = strings("values")
        for (folder in listOf("values", "values-zh-rTW", "values-ja")) {
            val texts = strings(folder)
            assertEquals(folder, english.keys, texts.keys)
            for ((name, text) in texts) {
                assertTrue("$folder/$name is empty", text.isNotBlank())
                assertEquals("$folder/$name", argument.findAll(english.getValue(name)).map { it.value }.toList(), argument.findAll(text).map { it.value }.toList())
            }
            // CC BY 3.0 asks for the author, the work, the licence and that it was changed.
            for (phrase in listOf("Alexander Holm", "Salamander Grand Piano V3", "CC BY 3.0", "VS Chamber Orchestra: Community Edition")) {
                assertTrue("$folder lacks $phrase", texts.getValue("audio_music_credit").contains(phrase))
            }
        }
    }

    @Test
    fun theActivityTellsTheMusic_whenItIsInFront_andWhenItEnds() {
        val activity = StringsAndWiringTestSources.source("MainActivity.kt")
        fun body(name: String) = activity.substringAfter("override fun $name() {").substringBefore("\n    }\n")
        assertTrue(body("onResume").contains("audio.setInFront(true)"))
        assertTrue(body("onPause").contains("audio.setInFront(false)"))
        assertTrue(body("onDestroy").contains("audio.release()"))
        assertTrue(activity.contains("LocalAudioEngine provides audio"))
    }

    // endregion
}

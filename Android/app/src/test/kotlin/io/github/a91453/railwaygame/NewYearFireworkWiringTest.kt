package io.github.a91453.railwaygame

import android.media.AudioManager
import java.io.File
import java.io.IOException
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2027: the New Year fireworks on the 3D map, their far booms, and the switch that ends both. */
class NewYearFireworkWiringTest {
    private val taipei = ZoneId.of("Asia/Taipei")
    private fun at(text: String): Long = LocalDateTime.parse(text).atZone(taipei).toInstant().toEpochMilli()
    private val midnight = at("2027-01-01T00:00:00")
    private val ordinaryNight = at("2026-11-20T22:00:00")

    private fun stages(map: CameraMapRegion, id: String, latitude: Long, longitude: Long): List<FireworkStage> {
        val region = WorldRegionInfo(id, false, true, 640_000, 640_000, latitude, longitude, 0, 0)
        return Map3DNewYearFireworks.stages(map, SceneGeoFrame.of(region, emptyList()), 6.0) { _, _ -> Double.NaN }
    }

    private val taiwan = stages(CameraMapRegion.TAIWAN, "taiwan", 250_477_000L, 1_215_170_000L)
    private val hongKong = stages(CameraMapRegion.HONG_KONG, "hongKong", 222_850_160L, 1_141_583_660L)
    private val tower = taiwan.first { it.show == FireworkShow.TAIPEI_101 }

    /** From 1.2 km south of the middle of [stage]'s sky, looking north at it. */
    private fun south(stage: FireworkStage) = with(stage.centre) { SpeedSense3D.Eye(x, y, z + 1_200, x, y, z) }

    // region The map's frames

    /** The map without its Filament: its frames, and all it told the sound. */
    private inner class MapModel(stages: List<FireworkStage> = taiwan) {
        val told = ArrayList<FireworkBoom?>()
        var zonesAsked = 0
        val show = NewYearFireworkMapShow(zoneNow = { zonesAsked += 1; taipei }, onBoom = told::add).apply { place(stages) }
        val booms get() = told.filterNotNull()
        var camera = south(tower)

        fun frame(
            now: Long, festive: Boolean = true, reduceMotion: Boolean = false, clay: Boolean = false, mayDraw: Boolean = true,
            lights: Float = 1f, gameSeconds: Long? = null, tier: Map3DRideTier? = null,
        ) = show.step(festive, reduceMotion, clay, mayDraw, now, now / 1_000.0, lights, gameSeconds, camera, tier)

        /** 30 frames a second of [seconds] seconds; gives the most indices a frame had. */
        fun play(
            from: Long, seconds: Int, festive: Boolean = true, reduceMotion: Boolean = false, clay: Boolean = false,
            mayDraw: Boolean = true, lights: Float = 1f, gameSeconds: Long? = null,
        ): Int = (0 until seconds * 30).maxOf {
            frame(from + it * 1_000L / 30, festive, reduceMotion, clay, mayDraw, lights, gameSeconds)?.indexCount ?: 0
        }
    }

    @Test
    fun atMidnight_theMapDrawsSparks_andEachShellIsHeardOnce() {
        val map = MapModel()
        assertTrue(map.play(midnight, 60) > 1_000)
        // Decision 2419: the finale's, and none of an evening's salvos.
        val opened = Map3DNewYearFireworks.playing(FireworkMode.GALA, taiwan, with(map.camera) { FireworkPoint(x, y, z) })
            .filter { with(map.camera) { FireworkPoint(x, y, z) }.distanceTo(it.centre) < 5_000 }
            .flatMap { stage -> Map3DNewYearFireworks.finale(stage, midnight) }
        assertTrue(opened.size > 80)
        assertEquals(opened.size, map.booms.size)
        assertEquals(opened.map { it.bloomMillis / 1_000.0 }.sorted().first(), map.booms.minOf { it.triggerTimeSec }, 0.001)
        assertEquals("nothing was taken back", map.booms.size, map.told.size)
        for (boom in map.booms) {
            assertTrue("${boom.distanceMetres}", boom.distanceMetres in 0.0..6_000.0)
            assertTrue("${boom.pan}", boom.pan in -1f..1f)
            assertEquals("the distance is the synth's to take off", 1.0, boom.intensity, 0.0)
        }
    }

    @Test
    fun switchedOff_reduceMotion_clay_orNoStrengthToSpare_isNoSparkAndNoSound() {
        for ((what, play) in listOf<Pair<String, MapModel.() -> Int>>(
            "switched off" to { play(midnight, 30, festive = false) },
            "Reduce Motion" to { play(midnight, 30, reduceMotion = true) },
            "the clay overview" to { play(midnight, 30, clay = true) },
            "hot, short of memory or saving power" to { play(midnight, 30, mayDraw = false) },
            "by day" to { play(midnight, 30, lights = 0.2f) },
            "the light not known" to { play(midnight, 30, lights = Float.NaN) },
            "an ordinary night" to { play(ordinaryNight, 60) },
        )) {
            val map = MapModel()
            assertEquals(what, 0, map.play())
            assertEquals(what, emptyList<FireworkBoom?>(), map.told)
        }
        assertEquals("a map with no place for them", 0, MapModel(emptyList()).play(midnight, 30))
    }

    @Test
    fun switchedOffInTheMiddle_theNextFrameHasNone_andTheBoomsOnTheirWayAreForgottenOnce() {
        for (off in listOf<MapModel.(Long) -> NewYearFireworkScene3DBatch?>(
            { frame(it, festive = false) }, { frame(it, reduceMotion = true) }, { frame(it, clay = true) }, { frame(it, mayDraw = false) },
        )) {
            val map = MapModel()
            map.play(midnight, 20)
            val given = map.told.size
            assertTrue(given > 0)
            assertNull(map.off(midnight + 20_000))
            assertNull(map.off(midnight + 20_033))
            assertEquals("told once", given + 1, map.told.size)
            assertNull(map.told.last())
            // On again, with no need to open the map again: in the same second, and nothing is heard twice.
            val before = map.booms.map { it.triggerTimeSec }.toSet()
            val asked = map.zonesAsked
            map.frame(midnight + 20_040)
            assertNull(map.off(midnight + 20_050))
            map.frame(midnight + 20_060)
            assertEquals("looked at again at once", asked + 2, map.zonesAsked)
            assertTrue(map.play(midnight + 20_100, 20) > 0)
            assertTrue(map.booms.drop(given).none { it.triggerTimeSec in before })
        }
    }

    @Test
    fun theMapClosedOrCovered_silencesWhatIsOnItsWay_andOnlyIfThereIsAny() {
        val map = MapModel()
        map.show.hush()
        assertEquals(0, map.told.size)
        map.play(midnight, 20)
        map.show.hush()
        map.show.hush()
        assertEquals(1, map.told.count { it == null })
    }

    @Test
    fun anotherMap_takesItsBoomsAlong_butTheSameLandBuiltAgainDoesNot() {
        val map = MapModel()
        map.play(midnight, 20)
        map.show.place(taiwan.map { FireworkStage(it.show, it.points, it.tower) })
        assertTrue("the land was only built again", map.told.none { it == null })
        map.show.place(hongKong)
        assertNull(map.told.last())
        map.camera = south(hongKong.first { it.show == FireworkShow.VICTORIA_HARBOUR })
        assertTrue(map.play(midnight + 20_000, 20) > 0)
        map.show.place(emptyList())
        assertNull("nor on a map with none", map.told.last())
        assertNull(map.frame(midnight + 41_000))
    }

    @Test
    fun theTimeZoneIsAskedOnceASecond_notEachFrame_andNotAtAllWhenOff() {
        val map = MapModel()
        map.play(ordinaryNight, 10)
        assertEquals(10, map.zonesAsked)
        map.play(ordinaryNight + 10_000, 10, festive = false)
        assertEquals(10, map.zonesAsked)
        assertEquals("nor on a map with no place for them", 0, MapModel(emptyList()).also { it.play(midnight, 10) }.zonesAsked)
    }

    @Test
    fun theWorldsOwnNewYear_hasThemToo() {
        // The world's day 0 is a date of GameHolidayCalendar's; its 31 December, 21:00.
        val day = (0L..800L).first { GameHolidayCalendar.dateOfDay(it).let { date -> date.month == 12 && date.day == 31 } }
        assertTrue(MapModel().play(ordinaryNight, 30, gameSeconds = day * 86_400 + 21 * 3_600) > 0)
        assertEquals(0, MapModel().play(ordinaryNight, 30, gameSeconds = day * 86_400 + 12 * 3_600))
    }

    @Test
    fun theBuffersAreTheSameThroughTheNight_andNoFrameIsMoreThanTheyHold() {
        val map = MapModel(hongKong).apply { camera = south(hongKong.first { it.show == FireworkShow.VICTORIA_HARBOUR }) }
        val batches = HashSet<Int>()
        val vertices = HashSet<Int>()
        for (frame in 0 until 1_800) {
            val batch = map.frame(midnight + frame * 33L) ?: continue
            batches += System.identityHashCode(batch)
            vertices += System.identityHashCode(batch.vertices)
            assertTrue(batch.vertexCount <= NewYearFireworkScene3DBatch.MOST_VERTICES)
            assertTrue(batch.indexCount <= NewYearFireworkScene3DBatch.MOST_INDICES)
            assertEquals(batch.vertexCount * GameCoreNative.VERTEX_3D_BYTES, batch.vertices.remaining())
            assertTrue("a box Filament can cull by", batch.maxX > batch.minX && batch.maxY > batch.minY && batch.maxZ > batch.minZ)
        }
        assertEquals(1, batches.size)
        assertEquals(NewYearFireworkScene3DBatch.FRAMES, vertices.size)
    }

    /** Decision 2568: the box center/half-extents passed to Filament hold every corner (pure Kotlin so JDK 17 JVM tests never load Filament's Java 21 `Box` bytecode). */
    @Test
    fun theBoxGivenToFilament_isRoundEverySpark() {
        val map = MapModel()
        var seen = 0
        for (frame in 0 until 300) {
            val batch = map.frame(midnight + frame * 33L) ?: continue
            seen += 1
            assertTrue(batch.isDrawable)
            for (vertex in 0 until batch.vertexCount) {
                val at = vertex * GameCoreNative.VERTEX_3D_BYTES
                assertTrue(abs(batch.vertices.getFloat(at) - batch.centerX) <= batch.halfExtentX + 0.01f)
                assertTrue(abs(batch.vertices.getFloat(at + 4) - batch.centerY) <= batch.halfExtentY + 0.01f)
                assertTrue(abs(batch.vertices.getFloat(at + 8) - batch.centerZ) <= batch.halfExtentZ + 0.01f)
            }
        }
        assertTrue(seen > 100)
        assertFalse("nothing to draw", NewYearFireworkScene3DBatch().isDrawable)
        val filament = File(StringsAndWiringTestSources.mainDir(), "kotlin/io/github/a91453/railwaygame/FilamentMap3D.kt").readText()
        assertTrue(filament.contains("setCenter(batch.centerX, batch.centerY, batch.centerZ)"))
        assertTrue(filament.contains("setHalfExtent(batch.halfExtentX, batch.halfExtentY, batch.halfExtentZ)"))
    }

    /**
     * Decision 2568: in Filament 1.82.0 the native halves of these say they give a `Box` and give
     * none, which ends the app in ART. No JVM test can run them, so nothing may call them.
     */
    @Test
    fun noneOfFilamentsBrokenBoxCalls_isUsed() {
        val files = File(StringsAndWiringTestSources.mainDir(), "kotlin").walkTopDown()
            .filter { it.extension == "kt" && "com.google.android.filament" in it.readText() }.toList()
        assertTrue(files.any { it.name == "FilamentMap3D.kt" })
        val broken = Regex("""(?i)(\w*box|bounds)\s*(\(\s*\))?\s*\??\.\s*set\s*\(|\.\s*unionSelf\s*\(|\.\s*translateTo\s*\(|\bBox\s*\.\s*transform\s*\(""")
        for (file in files) assertNull(file.name, broken.find(file.readText())?.value)
        for (call in listOf("fireworkBox.set(", "mesh.bounds.set(", "Box().set(", "a.unionSelf(b)", "a.translateTo(", "Box.transform(")) {
            assertNotNull(call, broken.find(call))
        }
    }

    @Test
    fun theLightTier_drawsFewer() {
        fun most(tier: Map3DRideTier?): Int {
            val map = MapModel()
            return (0 until 900).maxOf { map.frame(midnight + it * 33L, tier = tier)?.indexCount ?: 0 }
        }
        assertTrue(most(Map3DRideTier.LIGHT) in 1..NewYearFireworkScene3DBatch.MOST_INDICES / 2)
        assertTrue(most(Map3DRideTier.LIGHT) < most(null))
    }

    @Test
    fun everyPattern_hasItsSound() {
        assertEquals(
            mapOf(
                FireworkPattern.PEONY to FireworkBoomStyle.PEONY,
                FireworkPattern.WILLOW to FireworkBoomStyle.WILLOW,
                FireworkPattern.RING to FireworkBoomStyle.PEONY,
                FireworkPattern.TOWER_CASCADE to FireworkBoomStyle.TOWER_CASCADE,
            ),
            FireworkPattern.entries.associateWith { it.boomStyle },
        )
        // Every sound there is has its shell, but the string of small shells: decision 2014 has none.
        assertEquals(setOf(FireworkBoomStyle.RAPID), FireworkBoomStyle.entries.toSet() - FireworkPattern.entries.map { it.boomStyle }.toSet())
        // By Taipei 101 the jets are heard as what they are.
        val map = MapModel()
        map.play(midnight, 60)
        assertEquals(setOf(FireworkBoomStyle.PEONY, FireworkBoomStyle.WILLOW, FireworkBoomStyle.TOWER_CASCADE), map.booms.map { it.style }.toSet())
    }

    // endregion
    // region The voice

    /** Takes what is written as fast as it comes; its clock goes on by what was written, as a device's does. */
    private class Sink(private val clock: Clock = Clock(), private val onWrite: () -> Unit = {}) : TrainSoundSink {
        override val sampleRate = 8_000
        val chunks = LinkedBlockingQueue<ShortArray>()
        @Volatile var closes = 0
        override fun write(samples: ShortArray) {
            onWrite()
            chunks.put(samples.copyOf())
            clock.seconds += samples.size / 2.0 / sampleRate
            Thread.sleep(0, 200_000)
        }
        override fun close() {
            closes += 1
        }
    }

    private class Clock {
        @Volatile var seconds = 100.0
    }

    private fun threads() = Thread.getAllStackTraces().keys.count { it.name == FireworkBoomVoice.THREAD_NAME && it.isAlive }

    private fun waitFor(what: String, isSo: () -> Boolean) {
        val until = System.nanoTime() + TimeUnit.SECONDS.toNanos(10)
        while (!isSo()) {
            assertTrue(what, System.nanoTime() < until)
            Thread.sleep(2)
        }
    }

    private fun boom(metres: Double, pan: Float = 0f, at: Double = 100.0) = FireworkBoom(FireworkBoomStyle.PEONY, at, metres, pan)
    private fun ShortArray.isQuiet() = all { it.toInt() == 0 }

    @Test
    fun aBoom_isHeardOnceItsSoundHasCome_onItsOwnSide_andThenTheThreadEnds() {
        val clock = Clock()
        val sink = Sink(clock)
        val voice = FireworkBoomVoice(open = { sink }, clockSeconds = { clock.seconds })
        voice.setGain(1f)
        assertEquals("nothing to hear, nothing starts", 0, threads())
        voice.boom(boom(metres = 686.0, pan = 1f))
        waitFor("it ends by itself") { sink.closes == 1 && threads() == 0 }
        val chunks = sink.chunks.toList()
        // 686 m is 2 s: 200 chunks of a hundredth.
        assertEquals(160, chunks.first().size)
        assertTrue("${chunks.indexOfFirst { !it.isQuiet() }}", chunks.indexOfFirst { !it.isQuiet() } in 199..204)
        fun power(side: Int) = chunks.sumOf { chunk -> chunk.indices.filter { it % 2 == side }.sumOf { chunk[it].toDouble() * chunk[it] } }
        assertTrue("on the right", power(1) > 4 * power(0))
        assertTrue("and a little on the left", power(0) > 0)
        assertTrue("a second of quiet, and no more", chunks.takeLast(100).all { it.isQuiet() } && !chunks.takeLast(110).all { it.isQuiet() })
    }

    @Test
    fun atHalfTheVolume_itIsHalfAsLoud() {
        fun peak(gain: Float): Int {
            val clock = Clock()
            val sink = Sink(clock)
            FireworkBoomVoice(open = { sink }, clockSeconds = { clock.seconds }).apply { setGain(gain) }.boom(boom(100.0))
            waitFor("it ends") { sink.closes == 1 }
            return sink.chunks.maxOf { chunk -> chunk.maxOf { abs(it.toInt()) } }
        }
        val full = peak(1f)
        assertTrue("$full", full > 1_000)
        assertEquals(full / 2.0, peak(0.5f).toDouble(), 3.0)
    }

    @Test
    fun silencedOrTurnedDown_itStopsAtOnce_andWhatWasOnItsWayNeverComes() {
        for (stop in listOf<(FireworkBoomVoice) -> Unit>({ it.silence() }, { it.setGain(0f) }, { it.setGain(Float.NaN) })) {
            val clock = Clock()
            val sinks = LinkedBlockingQueue<Sink>()
            val voice = FireworkBoomVoice(open = { Sink(clock).also(sinks::put) }, clockSeconds = { clock.seconds })
            voice.setGain(1f)
            voice.boom(boom(34.3, at = clock.seconds))
            voice.boom(boom(5_000.0, at = clock.seconds))
            val sink = sinks.poll(10, TimeUnit.SECONDS)!!
            waitFor("it sounds") { sink.chunks.any { !it.isQuiet() } }
            stop(voice)
            val written = sink.chunks.size
            waitFor("it closes") { sink.closes == 1 && threads() == 0 }
            assertTrue("no more than the one being written", sink.chunks.size <= written + 1)
            voice.setGain(1f)
            clock.seconds += 14
            voice.boom(boom(5_990.0, at = clock.seconds))
            val next = sinks.poll(10, TimeUnit.SECONDS)!!
            waitFor("the next one") { next.chunks.size > 300 }
            assertTrue("only the new one waits", next.chunks.take(300).all { it.isQuiet() })
            voice.release()
            waitFor("released") { threads() == 0 }
        }
    }

    @Test
    fun silencedBeforeTheDeviceIsReady_theBoomIsForgotten_andALateFailureIsNobodysAnyMore() {
        val clock = Clock()
        val ready = CountDownLatch(1)
        val sinks = LinkedBlockingQueue<Sink>()
        val opened = AtomicInteger()
        val failures = AtomicInteger()
        val voice = FireworkBoomVoice(
            open = {
                val isFirst = opened.incrementAndGet() == 1
                ready.await(10, TimeUnit.SECONDS)
                if (isFirst) throw IllegalStateException("too late")
                Sink(clock).also(sinks::put)
            },
            failed = { failures.incrementAndGet() },
            clockSeconds = { clock.seconds },
        )
        voice.setGain(1f)
        voice.boom(boom(34.3))
        waitFor("the first is being opened") { opened.get() == 1 }
        voice.silence()
        voice.boom(boom(5_990.0))
        waitFor("so is the second") { opened.get() == 2 }
        ready.countDown()
        val sink = sinks.poll(10, TimeUnit.SECONDS)!!
        waitFor("it plays") { sink.chunks.size > 300 }
        assertTrue("the first boom never comes", sink.chunks.take(300).all { it.isQuiet() })
        waitFor("one thread is left") { threads() == 1 }
        assertEquals(0, failures.get())
        voice.release()
        waitFor("released") { threads() == 0 }
    }

    @Test
    fun atNoVolume_orOnceReleased_nothingStarts() {
        val opened = AtomicInteger()
        val voice = FireworkBoomVoice(open = { opened.incrementAndGet(); Sink() })
        voice.boom(boom(100.0))
        voice.setGain(1f)
        voice.release()
        voice.boom(boom(100.0))
        Thread.sleep(20)
        assertEquals(0, opened.get())
        assertEquals(0, threads())
    }

    @Test
    fun aDeviceThatCannotPlay_isSilent_andTriedAgainOnlyAfterASilence() {
        for (sink in listOf<() -> TrainSoundSink>({ throw IllegalStateException("no AudioTrack") }, { Sink { throw IOException("no") } })) {
            val opened = AtomicInteger()
            val failures = AtomicInteger()
            val voice = FireworkBoomVoice(open = { opened.incrementAndGet(); sink() }, failed = { failures.incrementAndGet() }, firstWaitMillis = 1)
            voice.setGain(1f)
            voice.boom(boom(100.0))
            waitFor("it fails") { failures.get() == 1 && threads() == 0 }
            repeat(20) { voice.boom(boom(100.0)) }
            Thread.sleep(20)
            assertEquals("once, and three times more (decision 2615)", 4, opened.get())
            voice.silence()
            voice.boom(boom(100.0))
            waitFor("tried again") { failures.get() == 2 && threads() == 0 }
        }
    }

    // endregion
    // region The engine

    private class Booms : FireworkBoomOutput {
        val heard = ArrayList<FireworkBoom>()
        var level = -1f
        var silences = 0
        var releases = 0
        override fun boom(boom: FireworkBoom) {
            heard += boom
        }
        override fun setGain(gain: Float) {
            level = gain
        }
        override fun silence() {
            silences += 1
        }
        override fun release() {
            releases += 1
        }
    }

    private val booms = Booms()
    private lateinit var focusChanged: (Int) -> Unit

    private fun audio(music: MusicSettings = MusicSettings()) = AudioEngine(
        music, {},
        object : MusicOutput {
            override fun play() = Unit
            override fun pause() = Unit
            override fun setGain(gain: Float) = Unit
            override fun release() = Unit
        },
        fireworkOutput = booms,
    ) { changed ->
        focusChanged = changed
        object : MusicFocusSource {
            override fun request(use: FocusUse): MusicFocus = MusicFocus.HELD
            override fun abandon() = Unit
        }
    }

    @Test
    fun theBooms_followTheSoundEffectsSwitchAndVolume_andGiveWayToACall() {
        val audio = audio()
        audio.setTrainVolume(0.5f)
        assertEquals("not in front", 0f, booms.level, 0f)
        audio.setInFront(true)
        assertEquals(0.5f, booms.level, 0f)
        audio.setTrainSoundsOn(false)
        assertEquals(0f, booms.level, 0f)
        audio.setTrainSoundsOn(true)
        audio.setTrainVolume(1f)
        assertEquals("the mix is the synth's own", 1f, booms.level, 0f)
        focusChanged(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK)
        assertEquals(MusicState.DUCK_GAIN, booms.level, 0f)
        for (taken in listOf(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT, AudioManager.AUDIOFOCUS_LOSS)) {
            focusChanged(taken)
            assertEquals(0f, booms.level, 0f)
            focusChanged(AudioManager.AUDIOFOCUS_GAIN)
            assertEquals(1f, booms.level, 0f)
        }
        audio.setInFront(false)
        assertEquals("away from the game", 0f, booms.level, 0f)
    }

    @Test
    fun withTheMusicOff_theBoomsAreHeard() {
        audio(MusicSettings(on = false)).setInFront(true)
        assertEquals(1f, booms.level, 0f)
    }

    @Test
    fun theEngine_passesEachBoomOn_silencesOnNone_andNothingAfterItsEnd() {
        val audio = audio()
        audio.setInFront(true)
        val one = boom(500.0, pan = -0.5f)
        audio.playFireworkBoom(one)
        assertEquals(listOf(one), booms.heard)
        audio.playFireworkBoom(null)
        assertEquals(1, booms.silences)
        audio.release()
        audio.playFireworkBoom(one)
        audio.playFireworkBoom(null)
        audio.release()
        assertEquals(listOf(1, 1, 1), listOf(booms.heard.size, booms.silences, booms.releases))
    }

    // endregion
    // region What only a device can run, held by its source

    private val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
    private fun body(from: String): String {
        assertTrue(from, map.contains(from))
        return map.substringAfter(from).substringBefore("\n    }\n")
    }

    @Test
    fun theMap_readsOnlyTheBatchsOwnBooms() {
        assertTrue(map.contains("NewYearFireworkScene3DBatch()"))
        for (file in listOf("FilamentMap3D.kt", "AudioEngine.kt", "GameScreen.kt")) {
            val source = StringsAndWiringTestSources.source(file)
            // Decision 2014's own cues are the same shells: with both, each would boom twice.
            assertFalse(file, source.contains("Map3DNewYearFireworks.booms(") || source.contains("FireworkBoomCue"))
        }
        assertEquals(1, Regex("""\.cue\(""").findAll(map).count())
    }

    @Test
    fun theSparks_haveOneMeshThatCastsNoShadow_andGoesWithTheMap() {
        val make = body("private fun makeFireworks(")
        for (part in listOf(
            "buildVertexBuffer(NewYearFireworkScene3DBatch.MOST_VERTICES)", ".indexCount(NewYearFireworkScene3DBatch.MOST_INDICES)",
            ".castShadows(false)", ".receiveShadows(false)", ".also(loadedMeshes::add)",
        )) assertTrue(part, make.contains(part))
        assertEquals("made in one place", 1, Regex("""[^n] makeFireworks\(""").findAll(map).count())

        // Each frame writes into them and makes none.
        val show = body("private fun showFireworks(")
        assertTrue(show.contains("fireworkMesh ?: makeFireworks(batch)"))
        // Decision 2568: the mesh's own box, and never an empty one to build with, nor a map already gone.
        assertTrue(show.contains("mesh.bounds.enclose(batch)") && show.contains("setAxisAlignedBoundingBox(instance, mesh.bounds)"))
        assertTrue(make.contains("Box().apply { enclose(first) }"))
        assertTrue(show.trimStart().substringAfter("{").trimStart().startsWith("if (destroyed) return"))
        assertTrue(show.contains("setBufferAt(engine, 0, batch.vertices)"))
        assertTrue(show.contains("0, batch.indexCount,"))
        assertTrue(show.contains("?: return hideFireworks()"))
        for (made in listOf("Builder(", "allocate", " Box(")) assertFalse(made, show.contains(made))

        val destroy = body("    fun destroy() {")
        val entity = destroy.indexOf("destroyEntityIfAlive(fireworkEntity)")
        val buffers = destroy.indexOf("for (m in loadedMeshes)")
        assertTrue("$entity, $buffers", entity in 0 until buffers)
        assertTrue(destroy.substring(buffers).contains("engine.destroyVertexBuffer(m.vertexBuffer)\n            engine.destroyIndexBuffer(m.indexBuffer)"))
        assertTrue("the material after them", buffers < destroy.indexOf("engine.destroyMaterial(material)"))
    }

    @Test
    fun theFrame_asksWithAllThatHidesThem_fromTheEyeItIsSeenBy() {
        val show = body("private fun showFireworks(")
        for (given in listOf(
            "festiveDecorationsEnabled = festiveDecorations,", "reduceMotion = AndroidMotionPolicy.isReduced,",
            "clayOverview = clayMode != 0f,", "mayDraw = mayFlySleigh(),", "clockSec = FireworkBoom.clockSeconds(),",
            "tier = rideQuality.tier,",
        )) assertTrue(given, show.contains(given))
        val frame = body("private fun updateTrainsAndCamera(")
        assertTrue(frame.indexOf("camera.lookAt(seen.x") in 0 until frame.indexOf("showFireworks(frame, seen, frameTimeNanos)"))
        assertTrue(body("    fun pause() {").contains("fireworks.hush()"))
        // On the ground of the land just uploaded.
        val upload = map.indexOf("controller.uploadCorridorMesh(sceneMesh)")
        assertTrue(upload in 0 until map.indexOf("controller.placeFireworks("))
        assertTrue(map.contains("LaunchedEffect(controller, sceneMesh, presetRegion, landmarkFrame?.originKey) {\n        controller.placeFireworks("))
    }

    @Test
    fun theSwitch_reachesTheMapAtOnce_forTheSleighToo() {
        assertTrue("on for a caller that says nothing", map.contains("festiveDecorationsEnabled: Boolean = FESTIVE_DECORATIONS_DEFAULT,"))
        val sleigh = map.substringAfter("// Decision 1973: Santa's sleigh over Christmas.").substringBefore("LaunchedEffect(controller, renderTier, runtimeGuard)")
        assertTrue("told again when it changes", sleigh.contains("LaunchedEffect(controller, regionFlow, lifecycle, festiveDecorationsEnabled) {"))
        val told = sleigh.indexOf("controller.setFestiveDecorations(festiveDecorationsEnabled)")
        val left = sleigh.indexOf("if (!festiveDecorationsEnabled) return@LaunchedEffect")
        assertTrue("$told, $left", told in 0 until left && left < sleigh.indexOf("repeatOnLifecycle"))
        val set = body("fun setFestiveDecorations(")
        for (gone in listOf("endSleigh()", "fireworks.hush()", "hideFireworks()")) assertTrue(gone, set.contains(gone))

        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val call = screen.substringAfter("                    FilamentMap3D(\n").substringBefore("\n                    )\n")
        assertTrue(call.contains("festiveDecorationsEnabled = festiveDecorations,"))
        assertTrue(call.contains("onFireworkBoom = { boom -> audio?.playFireworkBoom(boom) },"))
    }

    @Test
    fun theDevicesOwnWayOut_hasTwoChannelsForTheBooms() {
        val audio = StringsAndWiringTestSources.source("AudioEngine.kt")
        assertNotNull(Regex("""FireworkBoomVoice\(\s*open = \{ SynthTrack\(channels = 2\) }""").find(audio))
        assertNotNull(Regex("""TrainSoundVoice\(\s*open = \{ SynthTrack\(channels = 1\) }""").find(audio))
    }

    // endregion
}

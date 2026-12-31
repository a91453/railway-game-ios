package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveDoorSides.Car
import io.github.a91453.railwaygame.ManualDriveEngine.Outcome
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2503: which side the doors open on at the stop a run driven by hand goes to, in the driver's left and right.
 * The compass table and the fixed-seed sweep are `ManualDriveDoorSidesTests.swift`'s.
 */
class ManualDriveDoorSidesTest {
    private fun mirrored(sides: TrainDoorSides) =
        TrainDoorSides((if (sides.hasLeft) TrainDoorSide.RIGHT.rawBit else 0) or if (sides.hasRight) TrainDoorSide.LEFT.rawBit else 0)

    // The rules

    /** x east, y up, z south: facing a compass point, the one before it is on the left. Worked out here without the engine's own vectors. */
    @Test fun leftAndRightAreTheDrivers_whicheverWayTheTrainRuns() {
        val compass = listOf(ScenePoint3D(0f, 0f, -1f), ScenePoint3D(1f, 0f, 0f), ScenePoint3D(0f, 0f, 1f), ScenePoint3D(-1f, 0f, 0f))
        for (way in 0 until 4) {
            val ahead = compass[way]
            val left = compass[(way + 3) % 4]
            val right = compass[(way + 1) % 4]
            val cars = (0 until 3).map { Car(front = ahead * (-20f * it), back = ahead * (-20f * it - 19f)) }
            fun platform(side: ScenePoint3D, laidAhead: Boolean, up: Float = 0f): PlatformGuideGeometry {
                val along = if (laidAhead) ahead else ahead * -1f
                val across = ScenePoint3D(-along.z, 0f, along.x)
                val lift = ScenePoint3D(0f, up, 0f)
                return PlatformGuideGeometry(listOf(along * -100f + lift, along * 100f + lift), across.dot(side) * 1.6f)
            }
            for (laidAhead in listOf(true, false)) {
                val onLeft = platform(left, laidAhead)
                val onRight = platform(right, laidAhead)
                assertEquals("way $way", TrainDoorSides.LEFT, ManualDriveDoorSides.sides(cars, listOf(onLeft)))
                assertEquals("way $way", TrainDoorSides.RIGHT, ManualDriveDoorSides.sides(cars, listOf(onRight)))
                assertEquals("way $way", TrainDoorSides.BOTH, ManualDriveDoorSides.sides(cars, listOf(onLeft, onRight)))
                // Another storey's platform is not this train's.
                for (up in listOf(-6f, -1.5f, 1.5f, 6f)) {
                    assertEquals("$up m", TrainDoorSides.NONE, ManualDriveDoorSides.sides(cars, listOf(platform(left, laidAhead, up))))
                    assertEquals(TrainDoorSides.RIGHT, ManualDriveDoorSides.sides(cars, listOf(platform(left, laidAhead, up), onRight)))
                }
            }
        }
        val car = Car(ScenePoint3D.ZERO, ScenePoint3D(-19f, 0f, 0f))
        assertEquals("no platform, no side", TrainDoorSides.NONE, ManualDriveDoorSides.sides(listOf(car), emptyList()))
        val guide = PlatformGuideGeometry(listOf(ScenePoint3D.ZERO, ScenePoint3D(100f, 0f, 0f)), 1.6f)
        assertEquals(TrainDoorSides.NONE, ManualDriveDoorSides.sides(emptyList(), listOf(guide)))
    }

    @Test fun theSameFixedSeedSweepAsIos() {
        var state = 0x2503_D001_51DE_CAFEuL
        fun next(range: Int): Int {
            state += 0x9e3779b97f4a7c15uL
            var z = state
            z = (z xor (z shr 30)) * 0xbf58476d1ce4e5b9uL
            z = (z xor (z shr 27)) * 0x94d049bb133111ebuL
            return ((z xor (z shr 31)) % range.toULong()).toInt()
        }
        fun metres(range: Int): Float = (next(2 * range + 1) - range).toFloat() * 0.0625f
        fun place(range: Int, up: Int): ScenePoint3D {
            val x = metres(range)
            val y = metres(up)
            return ScenePoint3D(x, y, metres(range))
        }
        val ways = listOf(
            ScenePoint3D(10f, 0f, 0f), ScenePoint3D(-10f, 0f, 0f), ScenePoint3D(0f, 0f, 10f), ScenePoint3D(0f, 0f, -10f),
            ScenePoint3D(6f, 0f, 8f), ScenePoint3D(-6f, 0f, 8f), ScenePoint3D(8f, 0f, -6f), ScenePoint3D(-5f, 0f, 12f),
        )
        var fnv = 0xcbf29ce484222325uL
        val seen = HashSet<Int>()
        repeat(256) {
            val way = ways[next(ways.size)]
            val head = place(2_048, 256)
            val cars = (0..next(4)).map { Car(front = head + way * (it.toFloat() * -2f), back = head + way * (it.toFloat() * -2f - 1.5f)) }
            val guides = (0 until next(4)).map {
                val beside = cars[next(cars.size)]
                val along = if (next(4) == 0) ways[next(ways.size)] else way * (if (next(2) == 0) 1f else -1f)
                val middle = (beside.front + beside.back) * 0.5f + place(40, 40)
                PlatformGuideGeometry(listOf(middle + along * -2f, middle + along * 2f), metres(144))
            }
            val sides = ManualDriveDoorSides.sides(cars, guides)
            // Run the other way, the driver's sides change over.
            assertEquals(mirrored(sides), ManualDriveDoorSides.sides(cars.map { Car(it.back, it.front) }, guides))
            seen += sides.rawValue
            fnv = (fnv xor sides.rawValue.toULong()) * 0x100000001b3uL
        }
        assertEquals(setOf(0, 1, 2, 3), seen)
        assertEquals("ebe199b61fffdb65", fnv.toString(16))
    }

    /** Change iOS first, carry it over, then these locks. */
    @Test fun theRulesAndTheWordsAreIosOwn() {
        val rules = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/ManualDriveDoorSides.swift").readText()
        assertTrue(rules.contains("guard (car.front - car.back).length > 1 else { continue }"))
        assertTrue(rules.contains("drive.remaining <= Double(Map3DDriverHUD.approachMetres)"))
        val approach = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/DriverReadout.swift").readText()
        assertTrue(Regex("approachMetres(: Int64)? = 1_000\\b").containsMatchIn(approach))
        assertEquals(1_000.0, ManualDriveDoorSides.APPROACH_METRES, 0.0)
        val words = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DDriverHUD.swift").readText()
        val japanese = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_D_K.swift").readText()
        for (sides in listOf(TrainDoorSides.LEFT, TrainDoorSides.RIGHT, TrainDoorSides.BOTH)) {
            val (english, chinese, inJapanese) = listOf(AdvisorLanguage.ENGLISH, AdvisorLanguage.TRADITIONAL_CHINESE, AdvisorLanguage.JAPANESE)
                .map { requireNotNull(ManualDriveWords.doorSides(sides, it)) }
            assertTrue(words.contains("language.text(\"$english\", \"$chinese\")"))
            assertTrue(japanese.contains("\n$english\t$inJapanese\n"))
        }
    }

    // The words

    @Test fun theSideIsSaid_orNothing() {
        val chinese = AdvisorLanguage.TRADITIONAL_CHINESE
        assertEquals(listOf("左側開門", "右側開門", "雙側開門", null),
            listOf(TrainDoorSides.LEFT, TrainDoorSides.RIGHT, TrainDoorSides.BOTH, TrainDoorSides.NONE).map { ManualDriveWords.doorSides(it, chinese) })
        assertEquals("← 左側開門", ManualDriveDoorPrompt.of(TrainDoorSides.LEFT, chinese)!!.shown)
        assertEquals("右側開門 →", ManualDriveDoorPrompt.of(TrainDoorSides.RIGHT, chinese)!!.shown)
        assertEquals("← 雙側開門 →", ManualDriveDoorPrompt.of(TrainDoorSides.BOTH, chinese)!!.shown)
        for (language in AdvisorLanguage.entries) {
            assertNull(ManualDriveDoorPrompt.of(TrainDoorSides.NONE, language))
            for (open in listOf(true, false)) {
                assertEquals("as before", ManualDriveWords.doors(open, language), ManualDriveWords.doors(open, TrainDoorSides.NONE, language))
                assertTrue(ManualDriveWords.doors(open, TrainDoorSides.LEFT, language).startsWith(ManualDriveWords.doors(open, language)))
            }
        }
        assertEquals("車門已關 · 左側開門", ManualDriveWords.doors(false, TrainDoorSides.LEFT, chinese))
    }

    // On the map

    private val island = "v107-full-end-south-island"
    private val clock = ManualDriveTestClock()

    private fun Game() = ManualDriveTestGame(StringsAndWiringTestSources.repositoryFile("SaveFixtures/$island.json").readBytes(), 1)

    /** The platform the run's train stops at as a screen door site's, on the driver's right (1) or left (-1), its line laid the way the train runs or against it. */
    private fun site(run: ManualDriveTakeOver, right: Boolean, laidAhead: Boolean = true): ScreenDoorSite {
        val stop = run.track.origin + run.stopMetres * ManualDriveTrack.UNITS
        val line = (-6..1).map { stop + it * 20 * ManualDriveTrack.UNITS }.map { run.track.at(it) }.map {
            // As `ScreenDoorSite.of` gives it: at the paving's height.
            ScenePoint(run.scene.x(it).toFloat(), run.scene.y(it).toFloat() + ScreenDoorSite.PAVING_OVER_RAILS, run.scene.z(it).toFloat())
        }
        return ScreenDoorSite(
            if (laidAhead) line else line.reversed(), PlatformScreenDoors3D.TAIPEI_GATE, listOf(PlatformScreenDoors3D.METRO_DEFAULT),
            setOf(PlatformScreenDoors3D.Stand.FORWARD), side = if (right == laidAhead) 1 else -1, from = 0f, to = 96f,
        )
    }

    private fun ManualDriveController.takeHandle() {
        start(assists = true)
        repeat(3) { clock.pass(this, 0.02) }
        assertEquals(Reading.Phase.DRIVING, state.value!!.reading.phase)
    }

    @Test fun theCardSaysTheSideOfTheDrawnGates_nearTheStopAndAtIt() {
        val run = ManualDriveSamples.run(island)
        for (right in listOf(true, false)) for (laidAhead in listOf(true, false)) {
            val expected = if (right) TrainDoorSides.RIGHT else TrainDoorSides.LEFT
            val drive = ManualDriveController(Game(), CoroutineScope(Dispatchers.Unconfined))
            drive.setPlatforms(ManualDriveDoorSides.guides(listOf(site(run, right, laidAhead))))
            assertNull(drive.state.value)
            drive.takeHandle()
            assertEquals("the stop is far", TrainDoorSides.NONE, drive.state.value!!.doorSides)
            clock.driveToTheStop(drive) {
                val state = drive.state.value!!
                if (state.reading.phase == Reading.Phase.DRIVING) {
                    val metres = state.reading.remainingTenths!! / 10.0
                    if (metres > 1_001) assertEquals("$metres m", TrainDoorSides.NONE, state.doorSides)
                    if (metres < 999) assertEquals("$metres m", expected, state.doorSides)
                }
            }
            assertEquals(Outcome.STOPPED, drive.state.value!!.reading.result!!.outcome)
            assertEquals("where the player stopped", expected, drive.state.value!!.doorSides)
            drive.goOn()
            repeat(5) { clock.pass(drive, 0.1) }
            assertEquals(Reading.Phase.WAITING, drive.state.value!!.reading.phase)
            assertEquals("still there", expected, drive.state.value!!.doorSides)
            // Another land, with no gates: the side is not kept.
            drive.setPlatforms(emptyList())
            assertEquals(TrainDoorSides.NONE, drive.state.value!!.doorSides)
            drive.end()
        }
    }

    @Test fun noGatesDrawn_noSideSaid() {
        val drive = ManualDriveController(Game(), CoroutineScope(Dispatchers.Unconfined))
        drive.takeHandle()
        clock.driveToTheStop(drive) { assertEquals(TrainDoorSides.NONE, drive.state.value!!.doorSides) }
        assertEquals(TrainDoorSides.NONE, drive.state.value!!.doorSides)
    }

    @Test fun theCarsAskedAboutAreTheOnesDrawn() {
        val run = ManualDriveSamples.run(island)
        val head = run.track.origin + run.stopMetres * ManualDriveTrack.UNITS
        val cars = run.carsAt(head)
        assertEquals(run.cars, cars.size)
        assertTrue(cars.all { (it.front - it.back).length > 10f })
        val ahead = run.track.at(head + ManualDriveTrack.UNITS)
        val behind = run.track.at(head)
        val way = ScenePoint3D((ahead.x - behind.x).toFloat(), 0f, (ahead.y - behind.y).toFloat())
        assertTrue("its front the way it runs", cars.all { (it.front - it.back).dot(way) > 0f })
    }

    @Test fun theGameToldOfTheGatesTellsTheDrive() {
        assertTrue(StringsAndWiringTestSources.source("FilamentMap3D.kt").contains("latestOnScreenDoors(sites)"))
        assertTrue(
            StringsAndWiringTestSources.source("GameScreen.kt")
                .contains("onScreenDoors = { sites -> manualDrive.setPlatforms(ManualDriveDoorSides.guides(sites)) },"),
        )
        val screen = StringsAndWiringTestSources.source("ui/components/ManualDriveOverlay.kt")
        assertTrue(screen.contains("ManualDriveDoorPrompt.of(state.doorSides, language)"))
        assertTrue(screen.contains("ManualDriveWords.doors(state.doors == Doors.OPEN, state.doorSides, language)"))
        val bridge = StringsAndWiringTestSources.source("ManualDriveDoorSides.kt")
        assertFalse(Regex("import androidx?\\.").containsMatchIn(bridge))
    }
}

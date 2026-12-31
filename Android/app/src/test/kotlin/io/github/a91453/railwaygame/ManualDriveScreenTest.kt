package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveController.Doors
import io.github.a91453.railwaygame.ManualDriveEngine.LeverDirection
import io.github.a91453.railwaygame.ManualDriveEngine.Notch
import io.github.a91453.railwaygame.ManualDriveEngine.Outcome
import io.github.a91453.railwaygame.ManualDriveEngine.Protection
import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import io.github.a91453.railwaygame.ManualDriveEngine.Slip
import io.github.a91453.railwaygame.StringsAndWiringTestSources.source
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2405: what the driving screen says, offers and answers a finger with, and that the game shows it. */
class ManualDriveScreenTest {
    private val languages = AdvisorLanguage.entries
    private val driving = Reading.WAITING.copy(phase = Reading.Phase.DRIVING, speed = 40, remainingTenths = 5_000)

    // The stopping bar

    @Test fun theBarIsThereOverTheLast200Metres() {
        assertNull(ManualDriveStopBar.of(Reading.WAITING.copy(remainingTenths = 100)))
        assertNull(ManualDriveStopBar.of(driving.copy(remainingTenths = 2_010)))
        assertEquals(0.0, ManualDriveStopBar.of(driving.copy(remainingTenths = 2_000))!!.marker, 0.0)
        val states = listOf(6, 5, 0, -5, -6).map { ManualDriveStopBar.of(driving.copy(remainingTenths = it))!!.state }
        val (short, on, past) = ManualDriveStopBar.State.entries
        assertEquals(listOf(short, on, on, on, past), states)
        val shares = listOf(300.0, 200.0, 50.0, 10.0, 0.5, 0.0, -0.5, -5.0, -12.5, -40.0).map(ManualDriveStopBar::share)
        assertEquals(shares.sorted(), shares)
        assertEquals(0.0, shares.first(), 0.0)
        assertEquals(1.0, shares.last(), 0.0)
        assertTrue(ManualDriveStopBar.share(0.0) in ManualDriveStopBar.TARGET)
        assertEquals(0.0, ManualDriveStopBar.share(Double.NaN), 0.0)
    }

    @Test fun whereItWouldStopIsSaid() {
        fun aim(tenths: Int) = ManualDriveStopBar.Prediction.of(tenths).aim
        assertEquals(listOf("SHORT", "ON_TARGET", "PERFECT", "PERFECT", "ON_TARGET", "PAST"), listOf(-6, -5, -3, 3, 5, 6).map { aim(it).name })
        assertEquals("會差 4.2 m 沒到", ManualDriveStopBar.Prediction.of(-42).text(AdvisorLanguage.TRADITIONAL_CHINESE))
        val bar = ManualDriveStopBar.of(driving.copy(remainingTenths = 400))!!
        assertTrue(bar.value(AdvisorLanguage.ENGLISH, tooFastForAssist = true).contains("brake harder"))
        assertFalse(bar.value(AdvisorLanguage.ENGLISH, assisting = true, tooFastForAssist = true).contains("brake harder"))
    }

    // What to look out for

    @Test fun cautionsAreSaidWhileItRuns() {
        val signal = Reading.Caution(Protection.Cause.SIGNAL, 0, isBraking = false)
        val both = ManualDriveCaution.of(driving.copy(protection = signal, slip = Slip.Kind.SLIDE), AdvisorLanguage.TRADITIONAL_CHINESE)
        assertEquals(listOf("前方號誌停車：請等候", "滑走：煞車鬆一段"), both.map { it.text })
        assertEquals(emptyList<ManualDriveCaution>(), ManualDriveCaution.of(driving.copy(phase = Reading.Phase.OVER, protection = signal), AdvisorLanguage.ENGLISH))
        for (cause in Protection.Cause.entries) for (brakes in listOf(true, false)) for (kmh in listOf(0, 45)) {
            val said = languages.map { ManualDriveCaution.of(driving.copy(protection = Reading.Caution(cause, kmh, brakes)), it).single().text }
            assertEquals("$said", 3, said.toSet().size)
        }
    }

    // The handle

    @Test fun theHandleGoesTheWayOfTheMap() {
        fun at(latitude: Double, longitude: Double) = WorldRegionInfo(null, false, true, 0, 0, (latitude * 1e7).toLong(), (longitude * 1e7).toLong(), 0, 0)
        assertEquals(LeverDirection.PULL_FOR_POWER, ManualDriveHandle.direction(null))
        assertEquals(LeverDirection.PULL_FOR_POWER, ManualDriveHandle.direction(at(35.0, 135.0)))
        assertEquals(LeverDirection.PUSH_FOR_POWER, ManualDriveHandle.direction(at(66.5, 25.7)))
        assertEquals(
            ManualDriveEngine.StreetRegion.entries.map { it.name }.toSet(), Map3DRealGroundEngine.StreetRegion.entries.map { it.name }.toSet(),
        )
        for (direction in LeverDirection.entries) {
            val pitch = 18f
            val neutral = ManualDriveHandle.centre(Notch.NEUTRAL, direction, pitch)
            val towardsPower = if (direction == LeverDirection.PULL_FOR_POWER) 1 else -1
            // A tap beyond the handle and a drag that way agree, and so does the key.
            assertTrue(ManualDriveHandle.tapsPower(neutral + towardsPower * 30, neutral, direction))
            assertFalse(ManualDriveHandle.tapsPower(neutral - towardsPower * 30, neutral, direction))
            assertEquals(direction == LeverDirection.PUSH_FOR_POWER, ManualDriveHandle.upGivesPower(direction))
            assertEquals(Notch(2), ManualDriveHandle.dragged(Notch.NEUTRAL, towardsPower * pitch * 2, direction, pitch))
            assertEquals(Notch(-3), ManualDriveHandle.dragged(Notch.NEUTRAL, -towardsPower * pitch * 3, direction, pitch))
            assertEquals("past the last one", Notch.EMERGENCY, ManualDriveHandle.dragged(Notch.NEUTRAL, -towardsPower * pitch * 20, direction, pitch))
            // The finger that drags it stays on it.
            val moved = ManualDriveHandle.centre(Notch(4), direction, pitch) - neutral
            assertEquals(Notch(4), ManualDriveHandle.dragged(Notch.NEUTRAL, moved, direction, pitch))
        }
    }

    @Test fun whatIsFelt() {
        fun feel(from: Reading, to: Reading) = ManualDriveFeel.of(from, to)
        val near = driving.copy(remainingTenths = 20)
        assertNull(feel(driving, driving.copy(speed = 41)))
        assertEquals(ManualDriveFeel.STEP, feel(driving.copy(notch = Notch(1)), driving.copy(notch = Notch(2))))
        assertEquals(ManualDriveFeel.HEAVY, feel(driving.copy(notch = Notch(1)), driving))
        assertEquals(ManualDriveFeel.HEAVY, feel(driving, driving.copy(notch = Notch.EMERGENCY)))
        assertEquals(ManualDriveFeel.SOFT, feel(near, driving.copy(remainingTenths = 3)))
        assertEquals(ManualDriveFeel.WARNING, feel(driving.copy(remainingTenths = -5), driving.copy(remainingTenths = -9)))
        assertEquals(ManualDriveFeel.SOFT, feel(near, near.copy(isAssisting = true)))
        assertEquals(ManualDriveFeel.WARNING, feel(driving, driving.copy(slip = Slip.Kind.SPIN)))
        assertEquals(ManualDriveFeel.WARNING, feel(driving, driving.copy(protection = Reading.Caution(Protection.Cause.LIMIT, 45, true))))
        assertNull("a warning is not felt", feel(driving, driving.copy(protection = Reading.Caution(Protection.Cause.LIMIT, 45, false))))
        assertEquals(ManualDriveFeel.ARRIVED, feel(near, over(Outcome.STOPPED)))
        assertEquals(ManualDriveFeel.MISSED, feel(near, over(Outcome.PASSED)))
        assertNull("once", feel(over(Outcome.STOPPED), over(Outcome.STOPPED)))
    }

    // The card at a stop

    private fun over(outcome: Outcome) = driving.copy(
        phase = Reading.Phase.OVER, result = ManualDriveEngine.Result.create(outcome, 0.2, 3.0, 0.0, usedEmergency = false),
    )

    private fun key(at: Int) = DriveShiftSummaryEngine.LegKey(1, at, at.toLong())

    private fun shift(stops: Int): DriveShiftSummary = (1..stops).fold(DriveShiftSummary()) { shift, at ->
        shift.recording(DrivenRun(1, DrivenRun.Outcome.STOPPED, at * 10L, at * 1_000L, 0, usedEmergency = false, assisted = false), key(at))
    }

    private fun state(outcome: Outcome = Outcome.STOPPED, stops: Int = 1, settling: Boolean = false, goesOn: Boolean = true, doors: Doors = Doors.CLOSED) =
        ManualDriveController.State(
            over(outcome), 0, "B", null, ManualDriveEngine.Rail.DRY, shift(stops), null, settling,
            canContinue = outcome == Outcome.STOPPED && !settling && goesOn, hasMoreStops = goesOn, doors = doors, assists = true, isPaused = false,
        )

    @Test fun theCardOffersWhatCanBeDone() {
        assertNull(ManualDriveCard.of(state().copy(reading = driving)))
        assertEquals(ManualDriveCard(true, true, true, false, false, false), ManualDriveCard.of(state()))
        // While the game counts it the button is there and waits, and no report comes and goes.
        assertEquals(ManualDriveCard(true, false, true, false, false, true), ManualDriveCard.of(state(stops = 3, settling = true)))
        assertEquals(ManualDriveCard(true, true, true, false, false, true), ManualDriveCard.of(state(stops = 3)))
        // The last stop of a shift: its report, and no train left to drive again.
        assertEquals(ManualDriveCard(false, false, true, false, true, false), ManualDriveCard.of(state(stops = 3, goesOn = false)))
        // Past the stop: the report, and a new shift from the next departure.
        assertEquals(ManualDriveCard(false, false, false, true, true, false), ManualDriveCard.of(state(Outcome.PASSED, stops = 2, doors = Doors.NONE)))
        assertEquals(ManualDriveCard(false, false, false, false, false, false), ManualDriveCard.of(state(Outcome.TIMED_OUT, doors = Doors.NONE)))
    }

    @Test fun aLegIsToldOnce_andTheShiftAddsUp() {
        val one = shift(1)
        val again = one.recording(DrivenRun(1, DrivenRun.Outcome.STOPPED, 0, 0, 0, usedEmergency = false, assisted = false), key(1))
        assertEquals(one, again)
        assertNull(DriveShiftSummaryEngine.stopNumberText(0, AdvisorLanguage.ENGLISH))
        assertEquals("本班第 3 站", DriveShiftSummaryEngine.stopNumberText(shift(2).legCount, AdvisorLanguage.TRADITIONAL_CHINESE))
        val report = shift(3).report(AdvisorLanguage.TRADITIONAL_CHINESE)
        assertTrue("$report", report.summary.startsWith("3 站 · ") && report.stopping != null && report.timing != null && report.grade != null)
        val missed = DriveShiftSummary().recording(DrivenRun(1, DrivenRun.Outcome.PASSED, 4_000, 0, 0, usedEmergency = false, assisted = false), key(9))
        assertNull("nothing to say of a stop not made", missed.report(AdvisorLanguage.ENGLISH).stopping)
    }

    @Test fun everyWordIsSaidInThreeLanguages() {
        val words = listOf<(AdvisorLanguage) -> String>(
            ManualDriveWords::assistTitle, ManualDriveWords::assistHint, ManualDriveWords::assisting, ManualDriveWords::tooFast, ManualDriveWords::nextStop,
            ManualDriveWords::nextStopHint, ManualDriveWords::driveAgain, ManualDriveWords::driveAgainHint, ManualDriveWords::speed,
            ManualDriveWords::openDoors, ManualDriveWords::closeDoors, { ManualDriveWords.doors(true, it) }, { ManualDriveWords.doors(false, it) },
            { ManualDriveWords.pause(true, it) }, { ManualDriveWords.pause(false, it) }, ManualDriveStopBar::title,
        )
        for (word in words) {
            val said = languages.map(word)
            assertTrue("$said", said.all { it.isNotBlank() } && said.toSet().size == 3)
        }
        assertEquals("40 km/h，限速 35 km/h，已超速", ManualDriveWords.speedValue(driving.copy(limit = 35, isOverspeed = true), AdvisorLanguage.TRADITIONAL_CHINESE))
    }

    // Decision 2455: the world's train while it is waited for, and the weather

    /** What `Map3DDriverHUD` says of the same figures: its Swift source is locked, but for spacing and comments. */
    @Test fun theWaitedForTrainIsSaidAsOniOS() {
        assertSwiftSource("Sources/GamePresentation/Map3DDriverHUD.swift", "d4ca2c58df6e90e7b73edce72e37200799389fc398f175486a6ba41e2c58017a")
        val (english, chinese) = AdvisorLanguage.ENGLISH to AdvisorLanguage.TRADITIONAL_CHINESE
        val hud = DriverHudFacts.parse(ManualDriveSamples.bytes("hud-${ManualDriveSamples.ISLAND}"))!!
        assertEquals("下一站 黃竹坑 1.3 km 晚 36 秒", listOf(hud.placeLabel(chinese), hud.placeName, hud.distanceText, hud.latenessText(chinese)).joinToString(" "))
        assertEquals("29 km/h, 70 km/h in 180 m", hud.speedLabel(english))
        assertEquals("29 km/h，限速 75 km/h，180 m 後限 70 km/h", hud.copy(limitHereKmh = 75).speedLabel(chinese))
        assertNull(hud.promptText(english))
        val near = hud.copy(prompt = DriverHudFacts.Prompt.Approaching(640))
        assertEquals("Next stop 黃竹坑, 640 m", near.promptText(english))
        assertEquals("下一站 黃竹坑，剩 640 m", near.promptText(chinese))
        assertNull("no name, no prompt", near.copy(stationName = "").promptText(english))
        fun arrived(lateness: Long) = hud.copy(place = DriverHudFacts.Place.AT, metresToNext = null, prompt = DriverHudFacts.Prompt.Arrived(lateness))
        assertEquals(listOf("On time", "On time", "3 min late", "2 min early"), listOf(59L, -59L, 185L, -125L).map { arrived(it).promptText(english) })
        assertEquals("停靠", arrived(0).placeLabel(chinese))
        assertNull(arrived(0).distanceText)
        assertEquals("停靠 黃竹坑，晚 36 秒，離站後由你駕駛。", arrived(0).waitingLabel(chinese))
        assertEquals("nothing to say but that it is waited for", ManualDriveEngine.waitingText(english), hud.copy(place = null, stationName = null, metresToNext = null, latenessSeconds = null).waitingLabel(english))
    }

    @Test fun aSlipperyRailIsSaid_andADryOneIsNot() {
        for (rail in ManualDriveEngine.Rail.entries) {
            val said = languages.mapNotNull(rail::text)
            assertEquals("$rail: $said", if (rail == ManualDriveEngine.Rail.DRY) 0 else 3, said.toSet().size)
            assertEquals("it is said where the grip is less", rail.brakeShare != null, said.isNotEmpty())
        }
        assertTrue(overlay.contains("state.rail.text(language)"))
        for (part in listOf("state.waitedFor?.promptText(language)", "waitedFor.limitHereKmh else reading.limit", "waitedFor?.speedKmh ?: reading.speed")) assertTrue(part, overlay.contains(part))
    }

    // Wiring

    /** Decision 2455: GameCore is asked in the world as it stands, and the desk is there before the thread that looks at it. */
    @Test fun theGameAsksGameCoreItself() {
        val session = source("GameSession.kt")
        val settle = session.substringAfter("suspend fun settleDrivenRun(").substringBefore("private suspend fun <T : Any> askGameCore")
        assertTrue(settle.contains("manualDriveDesk.settle(ctx.world, run)"))
        for (word in listOf("saveBridge", "RealLineHandover", "goOnIn")) assertFalse(word, settle.contains(word))
        assertTrue(session.indexOf("private val manualDriveDesk = ManualDriveDesk()") in 1 until session.indexOf("private var loop = gameCoreThread"))
        assertTrue(session.contains("canDriveByHand = manualDriveDesk.canDrive(ctx.world, id)"))
    }


    private val screen = source("GameScreen.kt")
    private val overlay = source("ui/components/ManualDriveOverlay.kt")

    @Test fun backEndsTheDrivingFirst() {
        val driven = BackNavigationState(followingTrain = true, drivingByHand = true)
        assertEquals(BackAction.STOP_DRIVING, resolveBackAction(driven))
        assertEquals(BackAction.STOP_FOLLOW, resolveBackAction(driven.copy(drivingByHand = false)))
        assertNull(resolveBackAction(driven.copy(windowFocused = false)))
        assertTrue(screen.contains("BackAction.STOP_DRIVING -> manualDrive.leave()"))
        assertTrue(screen.contains("drivingByHand = isDriving,"))
    }

    @Test fun theMapIsShownTheDrivenTrain_andTheHudIsAway() {
        val map = screen.substringAfter("FilamentMap3D(\n").substringBefore("modifier = Modifier.fillMaxSize()")
        assertTrue(map.contains("frameFlow = manualDrive.frames,") && map.contains("followedTrainFlow = manualDrive.followed,"))
        assertTrue(screen.contains("while (isDriving) withFrameNanos { manualDrive.step(it) }"))
        assertTrue(screen.contains("if (!photoMode.isOpen && !isDriving) CompositionLocalProvider("))
        assertTrue(screen.contains("if (isDriving) ManualDriveOverlay("))
        assertTrue(screen.contains("LocalManualDriveEntry provides manualDriveEntry,"))
        assertTrue(screen.contains("if (!canGoOnDriving) manualDrive.end()"))
        assertTrue(screen.contains("isDrivingTrain = isDriving,"))
        assertNotNull(OpeningDeed.DROVE)
        assertTrue(source("OpeningFestival.kt").contains("deed = OpeningDeed.DROVE"))
        // The drawing of the map is not this decision's to change.
        assertFalse(source("FilamentMap3D.kt").contains("ManualDrive"))
    }

    /** Decision 2440: a station with no name is said as no station, not as a blank one. */
    @Test fun aStationWithNoNameIsNotReadOutAsABlank() {
        assertNull(DriverHudFacts.parse(ManualDriveSamples.bytes("hud-${ManualDriveSamples.CURVES}"))!!.copy(stationName = " ").placeName)
        val said = driving.label(AdvisorLanguage.ENGLISH, null)
        assertFalse(said, said.contains(", ,") || said.startsWith(",") || said.endsWith(": "))
    }

    @Test fun theAssistIsRemembered() {
        assertTrue(source("AppPreferences.kt").contains("prefs.getBoolean(KEY_MANUAL_DRIVE_STOP_ASSIST, true)"))
        assertTrue(screen.contains("miniMapPrefs?.saveManualDriveStopAssist(on)"))
    }

    @Test fun whatIsPressedIsLargeEnough_andTheColoursAreTheThemes() {
        // Everything pressed is one of the shared controls, which are never under 48 dp, or the track itself.
        assertFalse(overlay.contains(".clickable"))
        assertEquals("the track alone", 1, Regex("""\.pointerInput\(""").findAll(overlay).count())
        for (word in listOf("Color(0x1", "Color.White", "Color.Black", "TextAlign.Left", "TextAlign.Right", "AbsoluteAlignment")) assertFalse(word, overlay.contains(word))
        for (part in listOf("setProgress {", "CustomAccessibilityAction(", "disabled()", "liveRegion = LiveRegionMode.Polite", "AlongSafeHudBox(")) {
            assertTrue(part, overlay.contains(part))
        }
        assertFalse("what decides has no Android in it", Regex("import android[.]|compose[.](ui|foundation)").containsMatchIn(source("ManualDriveScreen.kt")))
        assertEquals(120f, followCardReserve(1f).value, 0f)
        assertTrue("the button's own row", followCardReserve(1.3f).value >= 74f + 46f * 1.3f + 48f)
    }
}

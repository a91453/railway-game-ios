package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1421: a train's badge is the line GameCore names for it, and the
 * train's own number where no line is known; never a line's name made up
 * from the train's number.
 */
class TrainLineBadgeTest {
    private val stride = GameCoreNative.TRAIN_3D_STRIDE

    private fun line(index: Int, code: String, colorRgb: Int = 0x8E44AD, id: Long = 100L + index) = LineSummary(
        index = index, id = id, name = "Line $index", code = code, colorRgb = colorRgb,
        isRing = false, isFreight = false, isHighSpeed = false, hasRuns = true, isOpenNow = true,
        stopCount = 5, assignedTrains = 2, activeTrains = 2, lateTrains = 0, maxLatenessSeconds = 0L,
        headwayMinutes = 6L, currentRiders = 0L, waitingAlongLine = 0L, todayBoardings = 0L,
        todayRevenueCents = 0L, todayCostCents = 0L, yesterdayBoardings = 0L, yesterdayRevenueCents = 0L,
        yesterdayCostCents = 0L, recordedPunctualityPermille = -1L, runCount = 0,
        serviceLevel = ServiceLevelKind.PEAK,
    )

    private fun followed(trainId: Long, lineIndex: Int) = TrainFollowState(
        trainId = trainId, sceneX = 0.0, sceneY = 0.0, sceneZ = 0.0, yawRadians = 0.0, bearingDegrees = 0.0,
        speedKmh = 0.0, state = 1, lineIndex = lineIndex, currentStationIndex = -1, nextStationIndex = -1,
        nextArrivalSeconds = -1L, latenessSeconds = -1L, cars = 4, carPitchMetres = 20.5, isWaitingAtStation = false,
    )

    private fun onTrack(vararg ids: Long): FloatArray {
        val out = FloatArray(ids.size * stride)
        ids.forEachIndexed { row, id -> out[row * stride] = id.toFloat() }
        return out
    }

    private val lines = listOf(line(0, "A"), line(1, "BL", colorRgb = 0x0070BD), line(2, "", id = 77L), line(3, "R", colorRgb = -1))

    // MARK: The badge

    @Test
    fun aTrainOnALine_showsThatLinesCodeAndColour() {
        assertEquals(TrainBadge.OnLine(1, "BL", 0x0070BD), TrainLineBadgeResolver.resolve(12L, 1, lines))
        assertEquals("A", TrainLineBadgeResolver.resolve(3L, 0, lines).label)
        // A line with no code shows its own number, as the lines panel does.
        assertEquals(TrainBadge.OnLine(2, "L77", 0x8E44AD), TrainLineBadgeResolver.resolve(12L, 2, lines))
        assertEquals("L77", lineCodeLabel(lines[2]))
        // A line with no colour of its own: the code still, the colour left to the screen.
        assertEquals(TrainBadge.OnLine(3, "R", null), TrainLineBadgeResolver.resolve(12L, 3, lines))
    }

    // Decision 1907 (iOS decision 1903): Taiwan High Speed Rail.
    private fun highSpeed(index: Int, code: String = "", colorRgb: Int = 0xDB5009) =
        line(index, code, colorRgb).copy(isHighSpeed = true)

    @Test
    fun taiwanHighSpeedRail_isHSR_andNeverTheWenhuLinesBR() {
        val lines = LineBadge.withAutomaticCodes(listOf(line(0, "BR", colorRgb = 0xC48C31), highSpeed(1)))
        assertEquals(TrainBadge.OnLine(1, "HSR", 0xDB5009), TrainLineBadgeResolver.resolve(700L, 1, lines))
        assertEquals("HSR", lineCodeLabel(lines[1]))
        assertEquals("BR", lineCodeLabel(lines[0]))
        // The line's own code stays blank: the train look kept under its name is still found (decision 1732).
        assertEquals("", lines[1].code)
        assertEquals(TrainLiveryOverride.lineKey(highSpeed(1)), TrainLiveryOverride.lineKey(lines[1]))
        // The fleet's line cards and filter say the same.
        val fleet = FleetOverviewMath.summarize(lines, emptyList())
        assertEquals(listOf("BR", "HSR"), fleet.lines.map { it.code })
    }

    @Test
    fun aCodeOrColourThePlayerChose_andASecondHighSpeedLine_areLeftAlone() {
        fun labels(vararg lines: LineSummary) = LineBadge.withAutomaticCodes(lines.toList()).map(::lineCodeLabel)
        assertEquals(listOf("T1"), labels(highSpeed(0, code = "T1")))
        assertEquals(listOf("L100"), labels(highSpeed(0, colorRgb = 0x0070BD)))
        assertEquals(listOf("L100"), labels(highSpeed(0, colorRgb = -1)))
        // The same orange on a line that is not high-speed.
        assertEquals(listOf("L100"), labels(line(0, "", colorRgb = 0xDB5009)))
        // The first alone is given it, and none when the player gave it to another line.
        assertEquals(listOf("HSR", "L101"), labels(highSpeed(0), highSpeed(1)))
        assertEquals(listOf("L100", "HSR"), labels(highSpeed(0), line(1, "HSR")))
        assertEquals(emptyList<String>(), labels())
    }

    @Test
    fun theSessionGivesTheCodes_beforeAnyScreenReadsTheLines() {
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue(session.contains("return LineBadge.withAutomaticCodes(lines)"))
        // The colour is the one iOS lays the line with.
        val railways = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/RealRailways.swift").readText()
        assertTrue(railways.contains("id: \"thsr_sched\", english: \"High Speed Rail\", chinese: \"高鐵\", operatorColor: RGB(0xDB5009)"))
        assertEquals(0xDB5009, LineBadge.TAIWAN_HIGH_SPEED_RGB)
    }

    /** Decision 2452: a line with no colour is the app's own on every screen, the same as on iOS. */
    @Test
    fun aLineWithNoColour_isTheAppsOwnEverywhere() {
        for (id in 0L..13L) {
            assertEquals(LineBadge.AUTOMATIC_COLORS[(id % 6).toInt()], LineBadge.colorOf(id, -1))
            assertEquals("the player's stays", 0x123456, LineBadge.colorOf(id, 0x123456))
        }
        assertEquals("black is a colour", 0, LineBadge.colorOf(3L, 0))
        // As iOS picks it: the same table, by the ID's remainder.
        val ios = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/LineBadge.swift").readText()
        assertTrue("automaticColors[abs(Int(id.rawValue)) % automaticColors.count]" in ios)
        assertTrue(LineBadge.AUTOMATIC_COLORS.joinToString(", ", "automaticColors = [", "]") { "0x%06X".format(it) } in ios)
        // Given where the lines are read, before the badges, the small map, the fleet and the postcard take them.
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue(session.contains("colorRgb = LineBadge.colorOf(metrics[0], metrics[1].toInt()),"))
        assertEquals(1, Regex("""\bLineSummary\($""", RegexOption.MULTILINE).findAll(session.replace("data class LineSummary(", "")).count())
        val own = LineBadge.colorOf(7L, -1)
        val lines = listOf(line(0, "", id = 7L, colorRgb = own))
        assertEquals(TrainBadge.OnLine(0, "L7", own), TrainLineBadgeResolver.resolve(1L, 0, lines))
        assertEquals(own, FleetOverviewMath.summarize(lines, emptyList()).lines.single().colorRgb)
    }

    /** Decision 2452: the frame rate shows only once its switch is on, as iOS's Show Frame Rate. */
    @Test
    fun theFrameRate_isHiddenUntilItsSwitchIsOn() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val calls = Regex("""(?<!fun )DevTelemetryLeaf\(""").findAll(screen).toList()
        assertTrue(calls.isNotEmpty())
        for (call in calls) {
            assertTrue(screen.substring(0, call.range.first).trimEnd().endsWith("if (showDevTelemetry) {"))
        }
    }

    @Test
    fun theBadgeDoesNotDependOnTheTrainsNumber() {
        // The placeholder it replaces made "EXP" of every third number and "MRT" of the rest.
        for (id in 0L..30L) {
            assertEquals("BL", TrainLineBadgeResolver.resolve(id, 1, lines).label)
            val alone = TrainLineBadgeResolver.resolve(id, null, lines)
            assertEquals(TrainBadge.OwnNumber(id), alone)
            assertFalse(alone.label == "EXP" || alone.label == "MRT")
        }
    }

    @Test
    fun withNoLineKnown_theBadgeIsTheTrainsOwnNumber() {
        assertEquals("T12", TrainLineBadgeResolver.resolve(12L, null, lines).label)
        // GameCore says the train is on no line.
        assertEquals(TrainBadge.OwnNumber(12L), TrainLineBadgeResolver.resolve(12L, TrainLineBadgeResolver.NO_LINE, lines))
        // An index the line list does not have (it is read once a second): no other line's name.
        assertEquals(TrainBadge.OwnNumber(12L), TrainLineBadgeResolver.resolve(12L, 4, lines))
        assertEquals(TrainBadge.OwnNumber(12L), TrainLineBadgeResolver.resolve(12L, 99, lines))
        assertEquals(TrainBadge.OwnNumber(12L), TrainLineBadgeResolver.resolve(12L, -7, lines))
        assertEquals(TrainBadge.OwnNumber(12L), TrainLineBadgeResolver.resolve(12L, 0, emptyList()))
    }

    @Test
    fun aLineIsFoundByItsIndex_notByItsPlaceInTheList() {
        // Line 1 could not be read: the list holds lines 0, 2 and 3.
        val gap = listOf(lines[0], lines[2], lines[3])
        assertEquals("L77", TrainLineBadgeResolver.resolve(5L, 2, gap).label)
        assertEquals("R", TrainLineBadgeResolver.resolve(5L, 3, gap).label)
        // Line 1 is not in the list: the train's number, not line 2's code from place 1.
        assertEquals(TrainBadge.OwnNumber(5L), TrainLineBadgeResolver.resolve(5L, 1, gap))
    }

    @Test
    fun theFollowedTrainsOwnAnswerComesFirst_andNeverSpeaksForAnotherTrain() {
        val known = mapOf(7L to 0, 8L to 2)
        // Read each tick, it is newer than what was asked a second ago.
        assertEquals(1, TrainLineBadgeResolver.lineIndexOf(7L, followed(7L, 1), known))
        assertEquals(TrainLineBadgeResolver.NO_LINE, TrainLineBadgeResolver.lineIndexOf(7L, followed(7L, -1), known))
        // Train 8 is not the followed one.
        assertEquals(2, TrainLineBadgeResolver.lineIndexOf(8L, followed(7L, 1), known))
        assertNull(TrainLineBadgeResolver.lineIndexOf(9L, followed(7L, 1), known))
        assertEquals(0, TrainLineBadgeResolver.lineIndexOf(7L, null, known))
        assertNull(TrainLineBadgeResolver.lineIndexOf(7L, null, emptyMap()))
    }

    // MARK: Asking GameCore, a few trains at a time

    @Test
    fun everyTrainOnTheTrackIsAsked_aFewEachPass() {
        val ids = LongArray(10) { 100L + it }
        val trains = onTrack(*ids)
        val asked = ArrayList<Long>()
        val directory = TrainLineDirectory(newPerPass = 4, refreshPerPass = 0)
        val lookup: (Long) -> Int? = { id -> asked += id; (id % 3L).toInt() }

        assertTrue(directory.update(trains, 10, lookup))
        assertEquals(listOf(100L, 101L, 102L, 103L), asked)
        assertEquals(4, directory.snapshot().size)
        assertTrue(directory.update(trains, 10, lookup))
        assertTrue(directory.update(trains, 10, lookup))
        assertEquals(ids.associate { it to (it % 3L).toInt() }, directory.snapshot())
        // All known, nothing to refresh: nothing asked, nothing changed.
        val before = asked.size
        assertFalse(directory.update(trains, 10, lookup))
        assertEquals(before, asked.size)
    }

    @Test
    fun aPassAsksNoMoreThanItsShare_howeverManyTrainsThereAre() {
        val trains = onTrack(*LongArray(500) { it.toLong() })
        val directory = TrainLineDirectory(newPerPass = 16, refreshPerPass = 8)
        var asked = 0
        repeat(60) {
            val before = asked
            directory.update(trains, 500) { asked += 1; 0 }
            assertTrue("a pass asked ${asked - before}", asked - before <= 16 + 8)
        }
        assertEquals(500, directory.snapshot().size)
    }

    @Test
    fun aTrainOnNoLine_isKnownAsSuch_andATrainOffTheTrackIsNotGuessed() {
        val directory = TrainLineDirectory(newPerPass = 8, refreshPerPass = 0)
        val trains = onTrack(1L, 2L, 3L)
        directory.update(trains, 3) { id ->
            when (id) {
                1L -> 4
                2L -> TrainLineBadgeResolver.NO_LINE
                else -> null
            }
        }
        assertEquals(mapOf(1L to 4, 2L to TrainLineBadgeResolver.NO_LINE), directory.snapshot())
        assertEquals(TrainBadge.OwnNumber(2L), TrainLineBadgeResolver.resolve(2L, directory.snapshot()[2L], listOf(line(0, "A"))))
        // Train 3 is asked again the next pass.
        directory.update(trains, 3) { id -> if (id == 3L) 0 else error("train $id asked again at once") }
        assertEquals(0, directory.snapshot()[3L])
    }

    @Test
    fun aTrainThatLeftTheTrackIsForgotten_andAskedAgainWhenItReturns() {
        val directory = TrainLineDirectory(newPerPass = 8, refreshPerPass = 0)
        directory.update(onTrack(1L, 2L, 3L), 3) { 0 }
        assertTrue(directory.update(onTrack(1L, 3L), 2) { error("known already") })
        assertEquals(setOf(1L, 3L), directory.snapshot().keys)
        // Back on the track, on another line now.
        directory.update(onTrack(1L, 2L, 3L), 3) { id -> if (id == 2L) 5 else error("known already") }
        assertEquals(5, directory.snapshot()[2L])
        // The count is held to what the array has, and no train at all forgets every one.
        assertTrue(directory.update(onTrack(1L), 0) { 0 })
        assertTrue(directory.snapshot().isEmpty())
    }

    @Test
    fun aChangedLineIsNoticed_inTurn() {
        val directory = TrainLineDirectory(newPerPass = 8, refreshPerPass = 2)
        val trains = onTrack(1L, 2L, 3L, 4L)
        var lineOfThree = 0
        val lookup: (Long) -> Int? = { id -> if (id == 3L) lineOfThree else 0 }
        directory.update(trains, 4, lookup)
        lineOfThree = 2
        // Two trains a pass: trains 1 and 2, then 3 and 4.
        val first = directory.update(trains, 4, lookup)
        val second = directory.update(trains, 4, lookup)
        assertTrue(first || second)
        assertEquals(2, directory.snapshot()[3L])
        // A train GameCore no longer answers for is unknown again, not kept on its old line.
        repeat(2) { directory.update(trains, 4) { id -> if (id == 3L) null else 0 } }
        assertFalse(directory.snapshot().containsKey(3L))
    }

    @Test
    fun anotherWorld_knowsNothingOfTheLastOnesTrains() {
        val directory = TrainLineDirectory()
        assertFalse(directory.clear())
        directory.update(onTrack(1L, 2L), 2) { 3 }
        val snapshot = directory.snapshot()
        assertTrue(directory.clear())
        assertTrue(directory.snapshot().isEmpty())
        // What the screen holds is its own copy.
        assertEquals(mapOf(1L to 3, 2L to 3), snapshot)
    }

    // MARK: The screens

    @Test
    fun noScreenMakesALineOfATrainsNumber() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertFalse(screen.contains("\"EXP\""))
        assertFalse(screen.contains("\"MRT\""))
        assertFalse(Regex("""% 3L == 0L""").containsMatchIn(screen))
        assertFalse(screen.contains("TransitLineColors.AirportPurple"))
        // The follow card and every row of the list go through the resolver.
        assertEquals(2, Regex("""AlongTrainBadge\(""").findAll(screen).count())
        assertTrue(screen.contains("TrainLineBadgeResolver.lineIndexOf(badgeId, followState, trainLines)"))
        assertTrue(screen.contains("TrainLineBadgeResolver.lineIndexOf(info.id, followed, trainLines)"))
        assertTrue(screen.contains("trainLinesFlow = session.trainLines"))

        val panels = StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt")
        assertTrue(panels.contains("TrainLineBadgeResolver.resolve(arr.trainId, arr.lineIndex, lines)"))
        assertFalse(panels.contains("\"T\${arr.trainId}\""))

        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue(session.contains("trainLineDirectory.update(trains3d, safe3d, lineIndexOfTrain)"))
        assertTrue(session.contains("if (trainLineDirectory.clear()) _trainLines.value = emptyMap()"))
        // Field 8 of what trainFollow writes is the line's index (TrainFollowState.fromFields).
        assertTrue(session.contains("const val TRAIN_FOLLOW_LINE_FIELD = 8"))
        val fields = DoubleArray(GameCoreNative.TRAIN_FOLLOW_STRIDE) { it.toDouble() }
        assertEquals(8, TrainFollowState.fromFields(fields)!!.lineIndex)
    }
}

package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files
import java.security.MessageDigest

/**
 * Decision 2203: Android 1:1 port of three pure-Swift `GamePresentation` rule
 * engines (4,676 Swift lines total, Swift 6.4.4):
 *
 * 1. [SaveLibraryEngine] (`Sources/GamePresentation/SaveLibrary.swift`, 1,758 lines)
 * 2. [NetworkSessionEngine] (`Sources/GamePresentation/NetworkSession.swift`, 1,801 lines)
 * 3. [DisplayTextEngine] (`Sources/GamePresentation/DisplayText.swift`, 1,117 lines)
 *
 * Includes raw & bare SHA-256 locks for all 3 Swift sources, constant parity
 * checks, JDK 17 determinism / single-top-level-object / privacy guards,
 * 3 full Swift 6.4.4 golden sweep SHA-256 parity locks (1,816 lines across all
 * 3 languages `en` / `zh` / `ja` produced by unmodified Swift 6.4.4
 * `GamePresentation` + `GameCore`), and targeted edge-case unit tests.
 */
class SaveSessionAndDisplayTextEnginesTest {
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/$path").readText()

    private fun sha256(text: String): String {
        val hex = "0123456789abcdef"
        val digest = MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray())
        val out = StringBuilder(digest.size * 2)
        for (b in digest) {
            val v = b.toInt() and 0xFF
            out.append(hex[v ushr 4])
            out.append(hex[v and 0x0F])
        }
        return out.toString()
    }

    private class SplitMix64(private var state: ULong) {
        fun nextU64(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun nextInt(bound: Int): Int = (nextU64() % bound.toULong()).toInt()
    }

    private val allLanguages = listOf(
        DisplayTextEngine.DisplayLanguage.ENGLISH,
        DisplayTextEngine.DisplayLanguage.TRADITIONAL_CHINESE,
        DisplayTextEngine.DisplayLanguage.JAPANESE,
    )

    private fun langTag(l: DisplayTextEngine.DisplayLanguage): String = when (l) {
        DisplayTextEngine.DisplayLanguage.ENGLISH -> "en"
        DisplayTextEngine.DisplayLanguage.TRADITIONAL_CHINESE -> "zh"
        DisplayTextEngine.DisplayLanguage.JAPANESE -> "ja"
    }

    private fun <T> unwrap(outcome: GameErrorOutcome<T>): T = when (outcome) {
        is GameErrorOutcome.Done -> outcome.value
        is GameErrorOutcome.Refused -> throw AssertionError("Unexpected refusal: ${outcome.error}")
    }

    private fun newGameWorld(): GameWorldEngine.GameWorld = GameWorldEngine.GameWorld(
        bounds = CatalogWorldBounds(1_048_576L, 1_048_576L),
        economy = GameEconomy(balance = Money(900_000_000L)),
        clock = GameClock(now = GameTime.ZERO, speed = GameSpeed.PAUSED),
    )

    // region 1. Swift source SHA-256 locks, constants, JDK 17 determinism & isolation guards

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = listOf(
            Triple(
                "GamePresentation/SaveLibrary.swift",
                "1ce9e25c8305ebb533445dff3b199ee2bb1b664652ccf7393112be590bb7905f",
                "694614b56fab0f4794b92f9f3b5c99259945cdc2a9b36fc16b09b7dcc3ad360d",
            ),
            Triple(
                "GamePresentation/NetworkSession.swift",
                "a29497638a2009c4ecab470e2ed125887e61df5745b2f662e5ab2012c0b23d08",
                "8fc362d53ee4514304fe28da84e05ab12f60c404a2a20e759900cb824d62dc74",
            ),
            Triple(
                "GamePresentation/DisplayText.swift",
                "a174fee3914eb3c32ee0ef6f030d0db621f86e05d26bd89c441d95ad86ab35f2",
                "7edccea343b98bf3e0d571471b074703fd3286f6aa9fc48a8b6bfa4d5193c40a",
            ),
        )
        for ((path, expectedRaw, expectedBare) in locks) {
            val raw = swift(path)
            assertEquals("$path raw SHA-256 drifted", expectedRaw, sha256(raw))
            val bare = raw.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$path bare SHA-256 drifted", expectedBare, sha256(bare))
        }
    }

    @Test
    fun constantsMatchSwiftSources() {
        fun intConst(file: String, name: String): Long {
            val match = checkNotNull(
                Regex("""static let $name(?:: (?:Int64|Int))? = ([\d_]+)""").find(swift(file)),
            ) { "$name in $file" }
            return match.groupValues[1].replace("_", "").toLong()
        }

        fun strConst(file: String, name: String): String {
            val match = checkNotNull(
                Regex("""static let $name = "([^"]+)"""").find(swift(file)),
            ) { "$name in $file" }
            return match.groupValues[1]
        }

        // SaveLibrary.swift constants
        assertEquals(intConst("GamePresentation/SaveLibrary.swift", "autosaveSlots"), SaveLibraryEngine.AUTOSAVE_SLOTS.toLong())
        assertEquals(intConst("GamePresentation/SaveLibrary.swift", "versionsKept"), SaveLibraryEngine.VERSIONS_KEPT.toLong())
        assertEquals(intConst("GamePresentation/SaveLibrary.swift", "maximumNameLength"), SaveLibraryEngine.MAXIMUM_NAME_LENGTH.toLong())
        assertEquals(strConst("GamePresentation/SaveLibrary.swift", "appName"), SaveLibraryEngine.APP_NAME)
        assertEquals(strConst("GamePresentation/SaveLibrary.swift", "autosaveFile"), SaveLibraryEngine.AUTOSAVE_FILE)
        assertEquals(strConst("GamePresentation/SaveLibrary.swift", "slotPrefix"), SaveLibraryEngine.SLOT_PREFIX)
        assertEquals(strConst("GamePresentation/SaveLibrary.swift", "newsSuffix"), SaveLibraryEngine.NEWS_SUFFIX)
        assertEquals(strConst("GamePresentation/SaveLibrary.swift", "nameSuffix"), SaveLibraryEngine.NAME_SUFFIX)
        assertEquals(strConst("GamePresentation/SaveLibrary.swift", "versionsFolder"), SaveLibraryEngine.VERSIONS_FOLDER)
        assertEquals(strConst("GamePresentation/SaveLibrary.swift", "deletingFolder"), SaveLibraryEngine.DELETING_FOLDER)
        assertEquals(strConst("GamePresentation/SaveLibrary.swift", "donePrefix"), SaveLibraryEngine.DONE_PREFIX)
        assertEquals(strConst("GamePresentation/SaveLibrary.swift", "autosaveVersionName"), SaveLibraryEngine.AUTOSAVE_VERSION_NAME)
        assertEquals(intConst("GamePresentation/SaveLibrary.swift", "format"), SaveLibraryEngine.HEADER_CACHE_FORMAT.toLong())

        // NetworkSession.swift & NetworkBuilding / MapScale constants
        assertEquals(intConst("GamePresentation/NetworkSession.swift", "platformStationReach"), NetworkSessionEngine.PLATFORM_STATION_REACH)
        assertEquals(100L * WorldCoordinate.UNITS_PER_METRE, NetworkSessionEngine.PLATFORM_BESIDE_REACH)
        assertEquals(22L * WorldCoordinate.UNITS_PER_METRE, NetworkSessionEngine.MINIMUM_SPACING)
        assertEquals(intConst("GamePresentation/MapScale.swift", "referenceLength"), NetworkSessionEngine.MAP_SCALE_REFERENCE_LENGTH)
        assertEquals(
            listOf(
                TrackProfileStructure.AUTOMATIC,
                TrackProfileStructure.SURFACE,
                TrackProfileStructure.ELEVATED,
                TrackProfileStructure.BRIDGE,
                TrackProfileStructure.TUNNEL,
            ),
            NetworkSessionEngine.OFFERED_STRUCTURES,
        )

        // DisplayText.swift constants & lookup tables
        assertEquals(500L * WorldCoordinate.UNITS_PER_METRE, DisplayTextEngine.NEAR_STATION_REACH)
        assertEquals(TrainType.allCases.size, DisplayTextEngine.TRAIN_TYPE_NAMES.size)
        for (tt in TrainType.allCases) {
            assertTrue("Missing TrainType name for ${tt.rawValue}", tt.rawValue in DisplayTextEngine.TRAIN_TYPE_NAMES)
        }
        assertEquals(20, DisplayTextEngine.LINE_COLOR_PRESET_NAMES.size)
        assertEquals(15, DisplayTextEngine.LINE_COLOR_HUE_NAMES.size)
    }

    @Test
    fun enginesAreJdk17DeterministicSingleTopLevelObjectAndPrivacyClean() {
        val engineFiles = mapOf(
            "SaveLibraryEngine.kt" to "SaveLibraryEngine",
            "NetworkSessionEngine.kt" to "NetworkSessionEngine",
            "DisplayTextEngine.kt" to "DisplayTextEngine",
        )
        val forbiddenApis = Regex("""\b(BreakIterator|SimpleDateFormat|Collator)\b|java\.time|java\.util\.Locale""")
        val topLevelDecl = Regex(
            """^(?:(?:internal|public|private)\s+)?(?:data\s+|sealed\s+|enum\s+|value\s+|abstract\s+)?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        for ((file, expectedObject) in engineFiles) {
            val raw = StringsAndWiringTestSources.source(file)
            val stripped = raw
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "")
                .replace(Regex("//.*"), "")
            val hit = forbiddenApis.find(stripped)
            assertNull("$file must not use BreakIterator, java.time, Locale or SimpleDateFormat (found ${hit?.value})", hit)
            val topLevelNames = topLevelDecl.findAll(stripped).map { it.groupValues[1] }.toList()
            assertEquals(
                "$file must only declare top-level object $expectedObject to prevent collisions",
                listOf(expectedObject),
                topLevelNames,
            )
        }
    }

    // endregion

    // region 2. Swift 6.4.4 Golden Sweep 1 — DisplayText.swift (1,402 lines)

    @Test
    fun swiftGoldenSweep1DisplayText() {
        val out = ArrayList<String>(1_500)

        // 1. groupedText
        val groupNums = listOf(
            0L, 1L, -1L, 9L, -9L, 99L, 100L, 999L, -999L, 1_000L, -1_000L,
            12_345L, -12_345L, 999_999L, 1_000_000L, 1_234_567_890L, Long.MAX_VALUE, Long.MIN_VALUE,
        )
        for (n in groupNums) {
            out.add("grp:$n=${DisplayTextEngine.groupedText(n)}")
        }

        // 2. WorldBounds.mapLabel
        val boundPairs = listOf(
            1_048_576L to 1_048_576L,
            1L to 3_199L,
            3_200L to 3_201L,
            32_768L to 24_576L,
            640_000L to 1_024_000L,
            6_400L to 64_000L,
        )
        for ((w, h) in boundPairs) {
            val b = CatalogWorldBounds(w, h)
            for (l in allLanguages) {
                out.add("mapLabel:${w}x$h:${langTag(l)}=${DisplayTextEngine.mapLabel(b, l)}")
            }
        }

        // 3. PlanPoint.placeText
        for ((x, y) in listOf(0L to 0L, 31L to 32L, 33L to 64L, 4_096L to 7_168L, 123_456L to 654_321L)) {
            val pt = CatalogPlanPoint(x, y)
            for (l in allLanguages) {
                out.add("pt:$x,$y:${langTag(l)}=${DisplayTextEngine.planPointPlaceText(pt, l)}")
            }
        }

        // 4. GameTime / GameDate / GameClock / GameSpeed
        val timeSecs = listOf(
            -86_401L, -86_400L, -61L, -60L, -1L, 0L, 1L, 59L, 60L, 540L, 30_615L,
            86_399L, 86_400L, 58L * 86_400L, 59L * 86_400L, 364L * 86_400L, 365L * 86_400L,
            491L * 86_400L + 8L * 3_600L + 40L * 60L,
            789L * 86_400L + 23L * 3_600L + 59L * 60L + 59L,
            790L * 86_400L,
            36525L * 86_400L + 12L * 3_600L + 5L * 60L + 7L,
        )
        for (s in timeSecs) {
            val t = GameTime(s)
            val d = DisplayTextEngine.gameTimeDate(t)
            out.add("date:$s=${d.day},${d.year},${d.month},${d.dayOfMonth},${d.weekday}")
            for (l in allLanguages) {
                out.add(
                    "gt:$s:${langTag(l)}=" +
                        "${DisplayTextEngine.gameTimeDisplayText(t, l)}|" +
                        "${DisplayTextEngine.gameTimeDisplayTextWithSeconds(t, l)}|" +
                        "${DisplayTextEngine.gameTimeCalendarText(t, l)}|" +
                        "${DisplayTextEngine.gameTimeShortCalendarText(t, l)}|" +
                        "${d.text(l)}|${d.shortText(l)}|${d.weekdayName(l)}",
                )
            }
        }
        for (speed in GameSpeed.entries) {
            for (l in allLanguages) {
                out.add(
                    "spd:${speed.rawValue}:${langTag(l)}=" +
                        "${DisplayTextEngine.gameSpeedLabel(speed, l)}|" +
                        "${DisplayTextEngine.gameSpeedAccessibilityName(speed, l)}",
                )
                for (s in listOf(5_400L, 5_401L)) {
                    val c = GameClock(now = GameTime(s), speed = speed)
                    out.add(
                        "clk:${speed.rawValue}:$s:${langTag(l)}=" +
                            "${DisplayTextEngine.gameClockDisplayText(c, l)}|" +
                            "${DisplayTextEngine.gameClockCalendarText(c, l)}|" +
                            "${DisplayTextEngine.gameClockShortCalendarText(c, l)}",
                    )
                }
            }
        }

        // 5. TrainType.title & Train.typeText & standardCarName
        for (l in allLanguages) {
            out.add("stdCar:${langTag(l)}=${DisplayTextEngine.standardCarName(l)}|${DisplayTextEngine.trainTypeText(null as TrainType?, l)}")
        }
        for (tt in TrainType.allCases) {
            for (l in allLanguages) {
                out.add("tt:${tt.rawValue}:${langTag(l)}=${DisplayTextEngine.trainTypeTitle(tt, l)}|${DisplayTextEngine.trainTypeText(tt, l)}")
            }
        }

        // 6. LineColor.hexText & nameText
        val presetRGBs = mutableListOf(
            0xF5F5F5, 0xEF5350, 0xFF7043, 0xFFD54F, 0xAED581, 0x66BB6A, 0x26A69A, 0x4DD0E1,
            0x42A5F5, 0x5C6BC0, 0xAB47BC, 0xEC407A, 0xFF80AB, 0xA1887F, 0x78909C, 0xFFCC02,
            0xFF6E40, 0x00E5FF, 0x69F0AE, 0xEEFF41,
            0x1273E0, 0x219E5C, 0xE08514, 0x7A47D1, 0x0D99B8, 0xD93D3D,
            0x000000, 0xFFFFFF, 0x808080, 0xDB5009, 0x663300, 0xFF0000, 0x00FF00, 0x0000FF,
        )
        val rng = SplitMix64(2203_01uL)
        repeat(150) { presetRGBs.add(rng.nextInt(0x1_000_000)) }
        for (rgb in presetRGBs) {
            for (l in allLanguages) {
                out.add("lc:$rgb:${langTag(l)}=${DisplayTextEngine.lineColorHexText(rgb)}|${DisplayTextEngine.lineColorNameText(rgb, l)}")
            }
        }

        // 7. World summaries, stationStopText, trainWhereText, position/path/rate text
        val world = GameWorldEngine.GameWorld(
            bounds = CatalogWorldBounds(200_000L, 200_000L),
            economy = GameEconomy(balance = Money(1_000_000_000L)),
            clock = GameClock(now = GameTime.ZERO, speed = GameSpeed.PAUSED),
        )
        for (l in allLanguages) {
            out.add("netSum0:${langTag(l)}=${DisplayTextEngine.networkSummary(world, l)}")
            out.add("staMissing:${langTag(l)}=${DisplayTextEngine.stationSummary(world, StationID(99L), l)}")
            out.add("whereMissing:${langTag(l)}=${DisplayTextEngine.trainWhereText(world, TrainID(99L), l) ?: "nil"}")
        }
        val n1 = unwrap(GameWorldOperationsEngine.buildTrackNode(world, WorldCoordinate(10_000L, 10_000L)))
        val n2 = unwrap(GameWorldOperationsEngine.buildTrackNode(world, WorldCoordinate(110_000L, 10_000L)))
        val n3 = unwrap(GameWorldOperationsEngine.buildTrackNode(world, WorldCoordinate(180_000L, 10_000L)))
        val e1 = unwrap(GameWorldOperationsEngine.buildTrackEdge(world, n1, n2))
        val e2 = unwrap(GameWorldOperationsEngine.buildTrackEdge(world, n2, n3))
        val t0 = unwrap(GameWorldOperationsEngine.purchaseTrain(world, "Unplaced"))
        for (l in allLanguages) {
            out.add("whereUnplaced:${langTag(l)}=${DisplayTextEngine.trainWhereText(world, t0.id, l) ?: "nil"}")
            out.add(
                "posUnplaced:${langTag(l)}=" +
                    "${DisplayTextEngine.trainPositionText(t0, l)}|" +
                    "${DisplayTextEngine.trainCarsText(t0, l)}|" +
                    "${DisplayTextEngine.trainPathText(t0, l)}|" +
                    "${DisplayTextEngine.trainMovementRateText(t0.movement, l)}",
            )
        }
        unwrap(GameWorldOperationsEngine.placeTrain(world, t0.id, TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 20_000L)))
        for (l in allLanguages) {
            out.add("whereNoSta:${langTag(l)}=${DisplayTextEngine.trainWhereText(world, t0.id, l) ?: "nil"}")
            out.add("posOnEdge:${langTag(l)}=${DisplayTextEngine.trainPositionText(GameWorldEngine.train(world, t0.id)!!, l)}")
        }
        val s1 = unwrap(GameWorldOperationsEngine.buildStation(world, "Central", CatalogPlanPoint(20_000L, 10_000L)))
        val s2 = unwrap(GameWorldOperationsEngine.buildStation(world, "Harbor", CatalogPlanPoint(90_000L, 10_000L)))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(world, s1.id, e1, 10_000L, 12_048L))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(world, s2.id, e1, 75_000L, 85_000L))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(world, s2.id, e2, 1_000L, 5_000L))
        for (l in allLanguages) {
            out.add("netSum2:${langTag(l)}=${DisplayTextEngine.networkSummary(world, l)}")
            out.add("sta1:${langTag(l)}=${DisplayTextEngine.stationSummary(world, s1.id, l)}|${DisplayTextEngine.stationPlaceText(s1, l)}")
            out.add("sta2:${langTag(l)}=${DisplayTextEngine.stationSummary(world, s2.id, l)}|${DisplayTextEngine.stationPlaceText(s2, l)}")
            out.add("node1:${langTag(l)}=${DisplayTextEngine.trackNodeDisplayText(n1, l)}|${DisplayTextEngine.trackEdgeDisplayText(e1, l)}")
        }
        val tShort = unwrap(GameWorldOperationsEngine.purchaseTrain(world, "Long4"))
        unwrap(GameWorldOperationsEngine.setTrainCars(world, tShort.id, 4))
        unwrap(GameWorldOperationsEngine.placeTrain(world, tShort.id, TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 12_048L)))
        unwrap(GameWorldOperationsEngine.setTrainContinuation(world, tShort.id, emptyList(), 12_048L))

        val tFit = unwrap(GameWorldOperationsEngine.purchaseTrain(world, "Fit2"))
        unwrap(GameWorldOperationsEngine.setTrainCars(world, tFit.id, 2))
        unwrap(GameWorldOperationsEngine.placeTrain(world, tFit.id, TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 82_000L)))
        unwrap(GameWorldOperationsEngine.setTrainContinuation(world, tFit.id, emptyList(), 82_000L))

        val tPath1 = unwrap(GameWorldOperationsEngine.purchaseTrain(world, "Path1"))
        unwrap(GameWorldOperationsEngine.placeTrain(world, tPath1.id, TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 50_000L)))
        unwrap(GameWorldOperationsEngine.setTrainContinuation(world, tPath1.id, emptyList(), 65_000L))

        val tPath2 = unwrap(GameWorldOperationsEngine.purchaseTrain(world, "Path2"))
        unwrap(GameWorldOperationsEngine.placeTrain(world, tPath2.id, TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 55_000L)))
        unwrap(GameWorldOperationsEngine.setTrainContinuation(world, tPath2.id, listOf(TrackTraversal(e2, TrackEdgeDirection.FORWARD)), 3_000L))

        val tPath3 = unwrap(GameWorldOperationsEngine.purchaseTrain(world, "Path3"))
        unwrap(GameWorldOperationsEngine.placeTrain(world, tPath3.id, TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.BACKWARD), 40_000L)))

        for (l in allLanguages) {
            out.add("stopShort:${langTag(l)}=${DisplayTextEngine.stationStopText(world, tShort.id, l) ?: "nil"}")
            out.add("stopFit:${langTag(l)}=${DisplayTextEngine.stationStopText(world, tFit.id, l) ?: "nil"}")
            out.add("whereNear:${langTag(l)}=${DisplayTextEngine.trainWhereText(world, tShort.id, l) ?: "nil"}")
            out.add("whereFar:${langTag(l)}=${DisplayTextEngine.trainWhereText(world, tPath1.id, l) ?: "nil"}")
            out.add("path1:${langTag(l)}=${DisplayTextEngine.trainPathText(GameWorldEngine.train(world, tPath1.id)!!, l)}")
            out.add("path2:${langTag(l)}=${DisplayTextEngine.trainPathText(GameWorldEngine.train(world, tPath2.id)!!, l)}")
            val tp3 = GameWorldEngine.train(world, tPath3.id)!!
            out.add("path3:${langTag(l)}=${DisplayTextEngine.trainPositionText(tp3, l)}|${DisplayTextEngine.trainPathText(tp3, l)}")
        }

        // 8. All GameError cases + currencies + betweenTunnels
        val samplePoint = CatalogPlanPoint(4_096L, 7_168L)
        val sampleTile = ZoningTile(1L, 2L)
        val allErrors: List<Pair<String, GameError>> = listOf(
            "invalidMapSize" to GameError.InvalidMapSize(0L, 5_120L),
            "outOfBounds" to GameError.OutOfBounds(samplePoint),
            "invalidName" to GameError.InvalidName,
            "insufficientFundsWhole" to GameError.InsufficientFunds(Money(50_000L), Money(1_234L)),
            "insufficientFundsCents" to GameError.InsufficientFunds(Money(150L), Money(140L)),
            "unknownTrain" to GameError.UnknownTrain(3L),
            "trainAlreadyPlaced" to GameError.TrainAlreadyPlaced(3L),
            "trainNotPlaced" to GameError.TrainNotPlaced(3L),
            "invalidTrainPosition" to GameError.InvalidTrainPosition,
            "invalidMovementRate" to GameError.InvalidMovementRate,
            "invalidContinuation" to GameError.InvalidContinuation,
            "clockOverflow" to GameError.ClockOverflow,
            "idsExhausted" to GameError.IdsExhausted,
            "invalidTimetable" to GameError.InvalidTimetable,
            "unknownStation" to GameError.UnknownStation(3L),
            "trainInService" to GameError.TrainInService(3L),
            "trainServiceActive" to GameError.TrainServiceActive(3L),
            "trainServiceNotActive" to GameError.TrainServiceNotActive(3L),
            "noTimetable" to GameError.NoTimetable(3L),
            "trainNotAtFirstStop" to GameError.TrainNotAtFirstStop(3L),
            "unknownLine" to GameError.UnknownLine(3L),
            "invalidLineStops" to GameError.InvalidLineStops,
            "invalidTrainPerformance" to GameError.InvalidTrainPerformance,
            "invalidLineDwell" to GameError.InvalidLineDwell,
            "invalidDispatchPattern" to GameError.InvalidDispatchPattern,
            "invalidServiceWindow" to GameError.InvalidServiceWindow,
            "invalidTrainsInService" to GameError.InvalidTrainsInService,
            "invalidServiceDay" to GameError.InvalidServiceDay,
            "invalidHeadway" to GameError.InvalidHeadway,
            "trainOnLine" to GameError.TrainOnLine(3L),
            "trainNotOnLine" to GameError.TrainNotOnLine(3L),
            "invalidLineRoutePreference" to GameError.InvalidLineRoutePreference,
            "invalidLineRuns" to GameError.InvalidLineRuns,
            "invalidLinePattern" to GameError.InvalidLinePattern,
            "unknownLinePattern" to GameError.UnknownLinePattern(2L),
            "invalidTrainLength" to GameError.InvalidTrainLength,
            "unknownTrackNode" to GameError.UnknownTrackNode(1L),
            "unknownTrackEdge" to GameError.UnknownTrackEdge(1L),
            "invalidTrackGeometry" to GameError.InvalidTrackGeometry,
            "trackNodeInUse" to GameError.TrackNodeInUse(1L),
            "trackEdgeInUse" to GameError.TrackEdgeInUse(1L),
            "trackTooSteep" to GameError.TrackTooSteep,
            "turnoutTooSteep" to GameError.TurnoutTooSteep,
            "invalidTrackStructure" to GameError.InvalidTrackStructure,
            "trackConflict" to GameError.TrackConflict(1L),
            "trackTooClose" to GameError.TrackTooClose(1L),
            "tracksWouldBeTooClose" to GameError.TracksWouldBeTooClose(1L, 2L),
            "trackEdgeInLineRoute" to GameError.TrackEdgeInLineRoute(1L),
            "trackEdgeHasPlatform" to GameError.TrackEdgeHasPlatform(1L),
            "invalidPlatform" to GameError.InvalidPlatform,
            "trackReserved" to GameError.TrackReserved(3L),
            "trackClosed" to GameError.TrackClosed(1L),
            "trainsShareTrack" to GameError.TrainsShareTrack(2L, 3L),
            "invalidStationDemand" to GameError.InvalidStationDemand,
            "invalidModeShift" to GameError.InvalidModeShift,
            "invalidFareRules" to GameError.InvalidFareRules,
            "invalidLoanAmount" to GameError.InvalidLoanAmount,
            "loanNeedsManagement" to GameError.LoanNeedsManagement,
            "loanNeedsLimitedFunds" to GameError.LoanNeedsLimitedFunds,
            "invalidTermLoan" to GameError.InvalidTermLoan,
            "stationDemandFromLand" to GameError.StationDemandFromLand,
            "invalidTransferGroup" to GameError.InvalidTransferGroup,
            "invalidScenario" to GameError.InvalidScenario,
            "trainTypeUnavailableHSR" to GameError.TrainTypeUnavailable("HSR"),
            "trainTypeUnavailableNil" to GameError.TrainTypeUnavailable(null),
            "buildingOverlaps" to GameError.BuildingOverlaps(1L),
            "buildingOnTrack" to GameError.BuildingOnTrack(1L),
            "buildingOnStation" to GameError.BuildingOnStation(1L),
            "unknownPlacedBuilding" to GameError.UnknownPlacedBuilding(1L),
            "invalidZoneArea" to GameError.InvalidZoneArea,
            "onWater" to GameError.OnWater(1L, 2L),
            "onSteepSlope" to GameError.OnSteepSlope(1L, 2L),
            "needsShore" to GameError.NeedsShore,
            "invalidBuildingLook" to GameError.InvalidBuildingLook,
            "museumAlreadyBuilt" to GameError.MuseumAlreadyBuilt(1L),
            "sightNeedsTourism" to GameError.SightNeedsTourism,
            "invalidDrivenRun" to GameError.InvalidDrivenRun,
            "groundNotLoaded" to GameError.GroundNotLoaded,
            "trackOverWater" to GameError.TrackOverWater,
            "structureTooHigh" to GameError.StructureTooHigh,
            "freightNotEnabled" to GameError.FreightNotEnabled,
            "freightFacilityExists" to GameError.FreightFacilityExists(1L),
            "noFreightFacility" to GameError.NoFreightFacility(1L),
            "buildingMaterialsNotEnabled" to GameError.BuildingMaterialsNotEnabled,
            "mapExpansionNotEnabled" to GameError.MapExpansionNotEnabled,
            "mapExpansionEnabled" to GameError.MapExpansionEnabled,
            "invalidMapTile" to GameError.InvalidMapTile,
            "invalidRidersStep" to GameError.InvalidRidersStep,
            "mapTileOwned" to GameError.MapTileOwned,
            "mapTileNotAdjacent" to GameError.MapTileNotAdjacent,
            "mapExpansionLocked" to GameError.MapExpansionLocked(5_000L),
            "tourismNotEnabled" to GameError.TourismNotEnabled,
            "unknownAttraction" to GameError.UnknownAttraction(1L),
            "attractionMaxedOut" to GameError.AttractionMaxedOut,
            "cityRequestsNotEnabled" to GameError.CityRequestsNotEnabled,
            "unknownCityRequest" to GameError.UnknownCityRequest(1L),
            "cityRequestLimit1" to GameError.CityRequestLimitReached(1L),
            "cityRequestLimit3" to GameError.CityRequestLimitReached(3L),
            "depotIsLineStop" to GameError.DepotIsLineStop(1L),
            "notADepot" to GameError.NotADepot(1L),
            "stationIsDepot" to GameError.StationIsDepot(1L),
            "stationIsSignal" to GameError.StationIsSignal(1L),
            "stationHasCommerce" to GameError.StationHasCommerce(1L),
            "stationCommerceMaxedOut" to GameError.StationCommerceMaxedOut,
            "noStationCommerce" to GameError.NoStationCommerce(1L),
            "stationIsExpanded" to GameError.StationIsExpanded(1L),
            "stationExpansionMaxedOut" to GameError.StationExpansionMaxedOut,
            "stationTooQuietToExpand" to GameError.StationTooQuietToExpand(12_500L),
            "stationNotFullToExpand" to GameError.StationNotFullToExpand,
            "lineAlreadyAcquired" to GameError.LineAlreadyAcquired,
            "invalidAcquisition" to GameError.InvalidAcquisition,
            "roadsNotEnabled" to GameError.RoadsNotEnabled,
            "roadsEnabled" to GameError.RoadsEnabled,
            "invalidRoads" to GameError.InvalidRoads,
            "stationOnRoad" to GameError.StationOnRoad(1L),
            "roadTooFar" to GameError.RoadTooFar,
            "unknownBusRoute" to GameError.UnknownBusRoute(1L),
            "invalidBusRoute" to GameError.InvalidBusRoute,
            "busStopOffRoad" to GameError.BusStopOffRoad,
            "busStopsNotConnected" to GameError.BusStopsNotConnected(0L),
            "roadTooSteep" to GameError.RoadTooSteep(1L, 2L),
            "notOwnRoad" to GameError.NotOwnRoad(1L, 2L),
            "roadInUse" to GameError.RoadInUse(1L),
            "trainCannotClimb" to GameError.TrainCannotClimb(1L),
            "trackSystemMismatch" to GameError.TrackSystemMismatch(1L),
            "trainTrackMismatch" to GameError.TrainTrackMismatch(1L),
            "trainGaugeMismatch" to GameError.TrainGaugeMismatch(1L),
            "unknownCableway" to GameError.UnknownCableway(1L),
            "invalidCableway" to GameError.InvalidCableway,
            "unknownFerryRoute" to GameError.UnknownFerryRoute(1L),
            "invalidFerryRoute" to GameError.InvalidFerryRoute,
            "pierNotBesideWater" to GameError.PierNotBesideWater(1L, 2L),
            "unknownAirRoute" to GameError.UnknownAirRoute(1L),
            "invalidAirRoute" to GameError.InvalidAirRoute,
            "airRouteAlreadyBought" to GameError.AirRouteAlreadyBought,
            "runwayTooShortCommuter" to GameError.RunwayTooShort(1L, ApronAircraftSize.COMMUTER),
            "runwayTooShortRegional" to GameError.RunwayTooShort(1L, ApronAircraftSize.REGIONAL),
            "runwayTooShortNarrow" to GameError.RunwayTooShort(1L, ApronAircraftSize.NARROW_BODY),
            "runwayTooShortWide" to GameError.RunwayTooShort(1L, ApronAircraftSize.WIDE_BODY),
            "invalidMelody" to GameError.InvalidMelody,
            "tooManyMelodies" to GameError.TooManyMelodies,
            "unknownPlayerMelody" to GameError.UnknownPlayerMelody(1L),
            "depotInUse" to GameError.DepotInUse(1L),
            "depotListedTwice" to GameError.DepotListedTwice(1L),
            "depotBlocksLine" to GameError.DepotBlocksLine(1L),
            "mapTileNotOwned" to GameError.MapTileNotOwned(sampleTile),
            "invalidGround" to GameError.InvalidGround,
            "invalidTerrain" to GameError.InvalidTerrain,
            "invalidLand" to GameError.InvalidLand,
        )
        for ((tag, err) in allErrors) {
            for (l in allLanguages) {
                out.add("err:$tag:${langTag(l)}=${DisplayTextEngine.gameErrorPlayerMessage(err, l)}")
            }
        }
        for ((tag, err) in listOf("conflict" to GameError.TrackConflict(1L), "tooClose" to GameError.TrackTooClose(1L), "other" to GameError.TrackTooSteep)) {
            for (l in allLanguages) {
                out.add("errTun:$tag:${langTag(l)}=${DisplayTextEngine.gameErrorPlayerMessage(err, l, betweenTunnels = true)}")
            }
        }
        for (cur in DisplayTextEngine.DisplayCurrency.entries) {
            for ((req, avail) in listOf(50_000L to 1_234L, 150L to 140L, 3_500L to 3_500L)) {
                for (l in allLanguages) {
                    out.add(
                        "funds:${cur.rawValue}:$req:$avail:${langTag(l)}=" +
                            DisplayTextEngine.insufficientFundsText(Money(req), Money(avail), "buy a train", l, cur),
                    )
                }
            }
        }

        // isBetweenTunnels
        val tunWorld = GameWorldEngine.GameWorld(
            bounds = CatalogWorldBounds(50_000L, 50_000L),
            economy = GameEconomy(balance = Money(1_000_000_000L)),
        )
        val tn1 = unwrap(GameWorldOperationsEngine.buildTrackNode(tunWorld, WorldCoordinate(5_000L, 10_000L, -640L)))
        val tn2 = unwrap(GameWorldOperationsEngine.buildTrackNode(tunWorld, WorldCoordinate(25_000L, 10_000L, -640L)))
        val te = unwrap(GameWorldOperationsEngine.buildTrackEdge(tunWorld, tn1, tn2, structure = TrackProfileStructure.TUNNEL))
        val crossGeom = TrackGeometry.of(WorldCoordinate(15_000L, 5_000L, -512L), WorldCoordinate(15_000L, 15_000L, -512L))
        out.add("bt1=${DisplayTextEngine.gameErrorIsBetweenTunnels(GameError.TrackConflict(te.number), crossGeom, TrackProfileStructure.TUNNEL, tunWorld)}")
        out.add("bt2=${DisplayTextEngine.gameErrorIsBetweenTunnels(GameError.TrackConflict(te.number), crossGeom, TrackProfileStructure.SURFACE, tunWorld)}")
        out.add("bt3=${DisplayTextEngine.gameErrorIsBetweenTunnels(GameError.TrackTooClose(te.number), crossGeom, TrackProfileStructure.TUNNEL, tunWorld)}")
        out.add("bt4=${DisplayTextEngine.gameErrorIsBetweenTunnels(GameError.TrackTooSteep, crossGeom, TrackProfileStructure.TUNNEL, tunWorld)}")

        val joined = out.joinToString("\n") + "\n"
        assertEquals("DisplayText sweep line count", 1402, out.size)
        assertEquals(
            "DisplayText sweep SHA-256 must match unmodified Swift 6.4.4",
            "37b714ffd189ee0f446b24240794f5b58ed225c28295b0e8a6ef0e97b5475fed",
            sha256(joined),
        )
    }

    // endregion

    // region 3. Swift 6.4.4 Golden Sweep 2 — SaveLibrary.swift (168 lines)

    @Test
    fun swiftGoldenSweep2SaveLibrary() {
        val out = ArrayList<String>(200)
        val baseEpoch = 1_790_942_400.0 // 2026-10-02T12:00:00Z
        fun date(offset: Double): Double = baseEpoch + offset

        // 1. Order displayName & SaveError playerMessage
        for (order in SaveLibraryEngine.Order.entries) {
            for (l in allLanguages) {
                out.add("order:${order.rawValue}:${langTag(l)}=${order.displayName(l)}")
            }
        }
        val saveErrors: List<Pair<String, SaveLibraryEngine.SaveError>> = listOf(
            "notASave" to SaveLibraryEngine.SaveError.NotASave,
            "newerVersion" to SaveLibraryEngine.SaveError.NewerVersion(999),
            "damaged" to SaveLibraryEngine.SaveError.Damaged,
            "fileSystem" to SaveLibraryEngine.SaveError.FileSystem,
            "tooLarge" to SaveLibraryEngine.SaveError.TooLarge,
        )
        for ((tag, err) in saveErrors) {
            for (l in allLanguages) {
                out.add("saveErr:$tag:${langTag(l)}=${err.playerMessage(l)}")
            }
        }

        // 2. agoText boundaries
        val now = date(100_000.0)
        val agoOffsets = listOf(
            -300.0, -0.5, 0.0, 0.4, 44.4, 44.5, 44.6, 45.0, 89.0, 89.4, 89.5, 90.0,
            900.0, 3_569.0, 3_570.0, 5_369.0, 5_370.0, 23.0 * 3_600.0, 23.5 * 3_600.0 - 1.0, 23.5 * 3_600.0,
            86_400.0, 3.0 * 86_400.0, 365.0 * 86_400.0,
        )
        for (s in agoOffsets) {
            val sLabel = if (s >= 1e7 && s == kotlin.math.floor(s)) "${s.toLong()}.0" else s.toString()
            for (l in allLanguages) {
                out.add("ago:$sLabel:${langTag(l)}=${SaveLibraryEngine.agoText(now - s, now, l)}")
            }
        }

        // 3. clockText across time zones
        for ((tag, tzSec) in listOf("utc" to 0, "tpe" to 8 * 3_600, "nyc" to -5 * 3_600, "ist" to 5 * 3_600 + 1_800)) {
            for (off in listOf(0.0, 3_660.0, -43_200.0, 86_399.0)) {
                out.add("clock:$tag:${off.toInt()}=${SaveLibraryEngine.clockText(date(off), tzSec)}")
            }
        }

        // 4. cleanName edge cases
        val rawNames = listOf(
            "", "   ", "\n\t \r\n", "  My\nfirst line  ", "A\r\n\r\nB\u0085C\u2028D\u2029E",
            "\u00A0\u3000臺北環線\u3000",
            "線".repeat(60),
            "線".repeat(100),
            "a".repeat(59) + "🚉X",
            "   hello   world   ",
        )
        for ((i, r) in rawNames.withIndex()) {
            out.add("clean:$i=${SaveLibraryEngine.cleanName(r) ?: "nil"}")
        }

        // 5. SaveSummary formatting & legacy x3 decoding
        val summaryCases = listOf(
            "v76+" to """{"seconds":0,"balance":900000000,"stations":0,"lines":0,"trains":0,"newTaiwanDollars":true}""",
            "v76+rw" to """{"seconds":49100000,"balance":212640000,"stations":1,"lines":1,"trains":1,"realWorld":true,"newTaiwanDollars":true}""",
            "v76+inf" to """{"seconds":86400,"balance":-500,"stations":5,"lines":3,"trains":4,"unlimitedFunds":true,"newTaiwanDollars":true}""",
            "legacy" to """{"seconds":3600,"balance":100000,"stations":2,"lines":1,"trains":3}""",
            "legacyFalse" to """{"seconds":3600,"balance":100000,"stations":2,"lines":1,"trains":3,"newTaiwanDollars":false}""",
            "legacyOverflow" to """{"seconds":0,"balance":4000000000000000000,"stations":0,"lines":0,"trains":0}""",
        )
        for ((tag, json) in summaryCases) {
            val s = try {
                SaveLibraryEngine.SaveSummary.fromJson(MultiRegionJson.parse(json))
            } catch (_: Exception) {
                null
            }
            if (s != null) {
                out.add("sum:$tag=${s.seconds},${s.balance},${s.stations},${s.lines},${s.trains},${s.realWorld?.toString() ?: "nil"},${s.unlimitedFunds?.toString() ?: "nil"}")
                for (l in allLanguages) {
                    out.add("sumTxt:$tag:${langTag(l)}=${s.dateAndFundsText(l)}|${s.networkText(l)}|${s.text(l)}")
                }
                val reenc = MultiRegionJson.encode(s.toJson())
                val round = SaveLibraryEngine.SaveSummary.fromJson(MultiRegionJson.parse(reenc))
                out.add("sumRT:$tag=${round == s}")
            } else {
                out.add("sum:$tag=ERR")
            }
        }

        // 6. Live SaveLibrary folder workflows
        val root = Files.createTempDirectory("save-sweep-2203").toFile()
        try {
            val dir = File(root, "saves")
            val hdrDir = File(root, "headers")
            val lib = SaveLibraryEngine.SaveLibrary(directory = dir, headersDirectory = hdrDir, tempDirectory = File(root, "tmp"))
            out.add("empty=${lib.entries().size}")

            val w1 = newGameWorld()
            unwrap(GameWorldOperationsEngine.buildStation(w1, "Alpha", CatalogPlanPoint(1_024L, 1_024L)))
            val w2 = w1.deepCopy().also { it.clock = it.clock.setSpeed(GameSpeed.NORMAL).advance(5L)!! }
            val w3 = w2.deepCopy().also { it.clock = it.clock.advance(5L)!! }

            val m1 = lib.save(w1, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = date(0.0), named = "  beta\n2  ")
            val m2 = lib.save(w2, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = date(60.0))
            lib.save(w3, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = date(120.0), named = "Alpha 10")
            val m4 = lib.save(w1, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = date(60.0), named = "Alpha 2")
            val a0 = lib.save(w2, kind = SaveLibraryEngine.Kind.AUTOSAVE, atEpochSeconds = date(30.0), row = m1.id)
            out.add("saved=${m1.id}|${m1.name ?: "nil"}|${m1.row ?: "nil"}|${m2.id}|${m4.id}|${a0.id}|${a0.row ?: "nil"}")

            File(dir, "broken.json").writeText("not json")
            File(dir, "autosave-0.json").writeBytes(SaveLibraryEngine.encode(w1, atEpochSeconds = date(10.0)))
            File(dir, "autosave-12.json").writeBytes(SaveLibraryEngine.encode(w1, atEpochSeconds = date(10.0)))
            File(dir, "autosave-\u0661.json").writeBytes(SaveLibraryEngine.encode(w1, atEpochSeconds = date(10.0)))

            val entries = lib.entries()
            out.add(
                "listed=" + entries.joinToString(",") {
                    "${it.id}:${if (it.kind == SaveLibraryEngine.Kind.AUTOSAVE) "A" else "M"}:${it.slot?.toString() ?: "-"}:${it.row ?: "-"}:${if (it.problem != null) "E" else "OK"}"
                },
            )
            for (order in SaveLibraryEngine.Order.entries) {
                val s = SaveLibraryEngine.sorted(entries, order)
                out.add("sorted:${order.rawValue}=" + s.joinToString(",") { "${it.id}(${it.name ?: ""})" })
            }
            out.add("newestAuto=${lib.newestAutosave()?.id ?: "nil"}")

            val v1 = lib.save(w2, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = date(200.0), row = m1.id)
            val v1Retry = lib.save(w2, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = date(210.0), row = m1.id)
            val v2 = lib.save(w3, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = date(220.0), row = m1.id)
            val v3 = lib.save(w1, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = date(230.0), row = m1.id)
            out.add("vers=${v1.earlierVersions},${v1Retry.earlierVersions},${v2.earlierVersions},${v3.earlierVersions}")
            out.add("earlier=" + lib.earlierVersions(v3).joinToString(",") { "${it.id}:${it.name ?: "nil"}:${it.row ?: "nil"}" })

            val dir2 = File(root, "slots")
            val lib2 = SaveLibraryEngine.SaveLibrary(directory = dir2, tempDirectory = File(root, "tmp"))
            for (k in 1..7) {
                val wk = newGameWorld().also { it.clock = it.clock.setSpeed(GameSpeed.NORMAL).advance(k.toLong())!! }
                val sw = lib2.saveAutosaveSlot(
                    world = wk,
                    atEpochSeconds = date(k.toDouble() * 900.0),
                    sparing = if (k == 6) "autosave-1.json" else null,
                )
                out.add("slot$k=${sw.entry.id}:${sw.entry.slot ?: -1}:rem=${sw.removed.joinToString(",")}")
            }
            out.add("slotsAfter=" + lib2.autosaves().joinToString(",") { it.id })

            val dir3 = File(root, "arch")
            val lib3 = SaveLibraryEngine.SaveLibrary(directory = dir3, tempDirectory = File(root, "tmp"))
            val rowEntry = lib3.save(w1, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = date(0.0))
            lib3.save(w2, kind = SaveLibraryEngine.Kind.AUTOSAVE, atEpochSeconds = date(60.0), row = rowEntry.id)
            val latestMap = lib3.latestAutosave()!!.map.getOrThrow()
            out.add("latestMap=${latestMap.bounds.width}x${latestMap.bounds.height}:${latestMap.geoAnchor == null}")
            val archived = lib3.archiveAutosave()
            out.add("archived=${archived?.id ?: "nil"}:${archived?.row ?: "nil"}")
            out.add("afterArch=" + lib3.entries().joinToString(",") { "${it.id}:ev=${it.earlierVersions}" })

            val renamed = lib3.rename(rowEntry, "臺北幹線")
            val unnamed = lib3.rename(renamed, "  \n ")
            out.add("ren=${renamed.name ?: "nil"}|${unnamed.name ?: "nil"}")
            val expFile = SaveLibraryEngine.exportFile(world = w1, atEpochSeconds = date(0.0), tempDirectory = File(root, "tmp"))
            out.add("expName=${expFile.name}")
            lib3.delete(rowEntry)
            out.add("afterDel=${lib3.entries().size}")
        } finally {
            root.deleteRecursively()
        }

        val joined = out.joinToString("\n") + "\n"
        assertEquals("SaveLibrary sweep line count", 168, out.size)
        assertEquals(
            "SaveLibrary sweep SHA-256 must match unmodified Swift 6.4.4",
            "55d0c397fafdd071321f3901a74d3298491dd870eed30f6a509d422f61f7c9df",
            sha256(joined),
        )
    }

    // endregion

    // region 4. Swift 6.4.4 Golden Sweep 3 — NetworkSession.swift (246 lines)

    /** Decision 2257: removing track within the refund window says what came back, which is what the balance gained. */
    @Test
    fun removingTrackSaysWhatCameBack() {
        for ((language, ending) in listOf(
            DisplayTextEngine.DisplayLanguage.ENGLISH to " 75% of the price came back: ",
            DisplayTextEngine.DisplayLanguage.TRADITIONAL_CHINESE to "已退還 75% 費用：",
            DisplayTextEngine.DisplayLanguage.JAPANESE to "費用の75%が戻りました：",
        )) {
            for (refunds in listOf(true, false)) {
                val w = newGameWorld()
                if (refunds) w.ruleModifiers = WorldRuleModifiers(misbuildRefundWindowSeconds = 60L)
                val a = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(2_048L, 4_096L, 0L)))
                val b = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(18_432L, 4_096L, 0L)))
                val edge = unwrap(GameWorldOperationsEngine.buildTrackEdge(w, a, b))
                val session = NetworkSessionEngine.NetworkSession(world = w, language = language)
                session.networkEdgePoint = NetworkSessionEngine.NetworkEdgePoint(edge, 512L)
                val before = w.economy.balance
                session.removeNetworkEdge()
                val text = checkNotNull(session.message).text
                val back = w.economy.balance - before
                assertEquals(refunds, back > Money.ZERO)
                assertEquals(text, refunds, text.contains(ending + DisplayTextEngine.DisplayCurrency.TWD.moneyText(back)))
                assertEquals(text, refunds, text.contains("75%"))
            }
        }
    }

    @Test
    fun swiftGoldenSweep3NetworkSession() {
        val out = ArrayList<String>(260)

        // 1. NetworkBuilding.lengthText & TrackStructure & TrackSectionKind
        for (u in listOf(-100L, -64L, -33L, -32L, -31L, -1L, 0L, 1L, 31L, 32L, 33L, 64L, 1_024L, 64_000L, 123_456L)) {
            for (l in allLanguages) {
                out.add("len:$u:${langTag(l)}=${NetworkSessionEngine.lengthText(u, l)}")
            }
        }
        out.add("offered=" + NetworkSessionEngine.OFFERED_STRUCTURES.joinToString(",") { it.rawValue })
        for (st in NetworkSessionEngine.OFFERED_STRUCTURES) {
            for (l in allLanguages) {
                out.add("st:${st.rawValue}:${langTag(l)}=${NetworkSessionEngine.structureName(st, l)}")
            }
        }
        for (k in listOf(
            TrackSectionKind.SURFACE, TrackSectionKind.EMBANKMENT, TrackSectionKind.CUTTING,
            TrackSectionKind.VIADUCT, TrackSectionKind.BRIDGE, TrackSectionKind.TUNNEL,
        )) {
            for (l in allLanguages) {
                out.add("sk:${k.rawValue}:${langTag(l)}=${NetworkSessionEngine.sectionKindName(k, l)}")
            }
        }

        // 2. MapScale.worldPoint & worldDistance
        val rng = SplitMix64(2203_03uL)
        for (r in listOf(16.0, 22.0, 32.0, 64.0, 128.5)) {
            repeat(15) {
                val x = (rng.nextInt(2000) - 1000).toDouble() + 0.5
                val y = (rng.nextInt(2000) - 1000).toDouble() - 0.25
                val p = NetworkSessionEngine.worldPoint(x, y, r)
                val d = NetworkSessionEngine.worldDistance(kotlin.math.abs(x), r)
                out.add("ms:$r:$x:$y=${p.x},${p.y},$d")
            }
        }

        // 3. NetworkAnchor.text
        val anchors = listOf(
            "node" to NetworkSessionEngine.NetworkAnchor.Node(TrackNodeID.node(7L)),
            "point" to NetworkSessionEngine.NetworkAnchor.Point(CatalogPlanPoint(100L, 200L)),
            "track" to NetworkSessionEngine.NetworkAnchor.Track(NetworkSessionEngine.NetworkEdgePoint(TrackEdgeID.edge(3L), 512L)),
        )
        for ((tag, a) in anchors) {
            for (l in allLanguages) {
                out.add("anc:$tag:${langTag(l)}=${a.text(l)}")
            }
        }

        // 4. NetworkOverlay.previewGlow / previewTracks
        val ov = NetworkSessionEngine.NetworkOverlay(
            preview = listOf(WorldCoordinate(0L, 0L), WorldCoordinate(1_000L, 0L)),
            crossing = listOf(WorldCoordinate(0L, 320L), WorldCoordinate(1_000L, 320L)),
            crossovers = listOf(
                listOf(WorldCoordinate(100L, 0L)),
                listOf(WorldCoordinate(200L, 0L), WorldCoordinate(400L, 320L)),
            ),
        )
        out.add("ov0=${ov.previewGlow.size},${ov.previewTracks.size}")
        ov.previewIsBuildable = true
        out.add("ov1=${ov.previewGlow.size},${ov.previewTracks.size}")
        ov.existing = listOf(listOf(WorldCoordinate(0L, 0L), WorldCoordinate(500L, 0L)))
        ov.newPieces = listOf(listOf(WorldCoordinate(500L, 0L), WorldCoordinate(1_000L, 0L)))
        out.add("ov2=${ov.previewGlow.size},${ov.previewTracks.size},${ov.previewTracks[0][0].x}")

        // 5. GameWorld.trackEdgeSummary & platformCarLength
        val w = GameWorldEngine.GameWorld(
            bounds = CatalogWorldBounds(65_536L, 32_768L),
            economy = GameEconomy(balance = Money(100_000_000L)),
            clock = GameClock(now = GameTime.ZERO, speed = GameSpeed.PAUSED),
        )
        out.add("carLen0=${NetworkSessionEngine.platformCarLength(w)}")
        w.realCarLengths = true
        out.add("carLen1=${NetworkSessionEngine.platformCarLength(w)}")
        w.realCarLengths = false

        val a = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(2_048L, 4_096L, 0L)))
        val b = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(18_432L, 4_096L, 0L)))
        val c = unwrap(GameWorldOperationsEngine.buildTrackNode(w, WorldCoordinate(38_432L, 4_096L, 512L)))
        val eLevel = unwrap(GameWorldOperationsEngine.buildTrackEdge(w, a, b, structure = TrackProfileStructure.SURFACE))
        val eSlope = unwrap(GameWorldOperationsEngine.buildTrackEdge(w, b, c, structure = TrackProfileStructure.AUTOMATIC))
        val stA = unwrap(GameWorldOperationsEngine.buildStation(w, "Central", CatalogPlanPoint(8_192L, 4_096L)))
        val stB = unwrap(GameWorldOperationsEngine.buildStation(w, "淡水站", CatalogPlanPoint(14_000L, 4_096L)))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(w, stA.id, eLevel, 2_000L, 6_096L))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(w, stB.id, eLevel, 10_000L, 14_096L))
        for (l in allLanguages) {
            out.add("edgeLevel:${langTag(l)}=${NetworkSessionEngine.trackEdgeSummary(w, eLevel, l) ?: "nil"}")
            out.add("edgeSlope:${langTag(l)}=${NetworkSessionEngine.trackEdgeSummary(w, eSlope, l) ?: "nil"}")
            out.add("edgeMissing:${langTag(l)}=${NetworkSessionEngine.trackEdgeSummary(w, TrackEdgeID.edge(999L), l) ?: "nil"}")
        }

        fun fmtAnchor(anc: NetworkSessionEngine.NetworkAnchor?): String = when (anc) {
            null -> "nil"
            is NetworkSessionEngine.NetworkAnchor.Node -> "node(GameCore.TrackNodeID.node(${anc.id.number}))"
            is NetworkSessionEngine.NetworkAnchor.Point -> "point(${anc.point.x},${anc.point.y})"
            is NetworkSessionEngine.NetworkAnchor.Track ->
                "track(GamePresentation.NetworkEdgePoint(edge: GameCore.TrackEdgeID.edge(${anc.point.edge.number}), distance: ${anc.point.distance}))"
        }

        // 6. Live NetworkSession flows in all 3 languages
        for (l in allLanguages) {
            val session = NetworkSessionEngine.NetworkSession(world = w.deepCopy(), language = l)
            session.tool = NetworkSessionEngine.Tool.NETWORK
            out.add("hint0:${langTag(l)}=${session.networkHintStandsInOptions}|${session.networkDraftText()}")
            for (h in listOf(-512L, 0L, 512L)) {
                session.networkHeight = h
                out.add("ht:$h:${langTag(l)}=${session.networkHeightText()}")
            }
            session.networkHeight = 0L

            session.tapNetwork(CatalogPlanPoint(2_560L, 4_200L), reach = 512L)
            out.add("tapNode:${langTag(l)}=${fmtAnchor(session.networkStart)}|${session.networkHintStandsInOptions}|${session.networkDraftText()}")
            session.clearNetworkDraft()

            session.tapNetwork(CatalogPlanPoint(8_192L, 4_200L), reach = 512L)
            out.add("tapTurnout:${langTag(l)}=${fmtAnchor(session.networkStart)}|${session.networkDraftText()}")
            session.tapNetwork(CatalogPlanPoint(16_384L, 12_288L), reach = 512L)
            out.add(
                "tapTurnoutEnd:${langTag(l)}=" +
                    "${session.networkDraftText()}|" +
                    "${session.networkPreview?.joinsStart?.toString() ?: "nil"}|" +
                    "${session.networkPreview?.problem ?: "ok"}",
            )
            session.clearNetworkDraft()

            session.tapNetwork(CatalogPlanPoint(4_096L, 16_384L), reach = 512L)
            session.tapNetwork(CatalogPlanPoint(12_288L, 16_384L), reach = 512L)
            out.add(
                "freeDraft:${langTag(l)}=" +
                    "${session.networkDraftText()}|" +
                    "${session.networkPreview?.freeFirstHint(l) ?: "nil"}|" +
                    "${session.networkPreview?.text(l) ?: "nil"}",
            )
            session.buildNetworkTrack()
            out.add("builtFree:${langTag(l)}=${session.message?.text ?: "nil"}")

            session.clearNetworkDraft()
            session.tapNetwork(CatalogPlanPoint(4_096L, 22_000L), reach = 100L)
            session.tapNetwork(CatalogPlanPoint(4_500L, 22_000L), reach = 100L)
            out.add(
                "tooClose:${langTag(l)}=" +
                    "${session.networkPreview?.problem ?: "nil"}|" +
                    "${session.networkPreview?.problemBrief ?: "nil"}",
            )

            session.setNetworkMode(NetworkSessionEngine.NetworkToolMode.PLATFORM)
            out.add("platHint0:${langTag(l)}=${session.networkHintStandsInOptions}|${session.networkDraftText()}")
            out.add("platLen0:${langTag(l)}=${session.platformLengthText()}|${session.shortPlatformNotice() ?: "nil"}")
            session.platformCars = 10
            session.tapNetwork(CatalogPlanPoint(8_192L, 16_384L), reach = 512L)
            val fitted = session.networkPlatformFittedSpan
            out.add(
                "platFitted:${langTag(l)}=" +
                    "${fitted?.cars ?: -1},${fitted?.length ?: -1}|" +
                    "${session.platformLengthText()}|" +
                    "${session.shortPlatformNotice() ?: "nil"}|" +
                    session.networkDraftText(),
            )
            out.add("platMenu:${langTag(l)}=" + session.platformStationMenuChoices.joinToString(";") { it.title })
            out.add("ownHelp:${langTag(l)}=${session.ownTrackPlatformHelp(stA)}")

            session.setNetworkMode(NetworkSessionEngine.NetworkToolMode.REMOVE)
            out.add("rem0:${langTag(l)}=${session.networkDraftText()}")
            session.tapNetwork(CatalogPlanPoint(8_192L, 4_096L), reach = 512L)
            out.add("remPicked:${langTag(l)}=${session.networkDraftText()}")
            out.add("remBlock:${langTag(l)}=${session.platformsBlockRemovalText(eLevel)}")
            for (p in session.platformsOnPickedEdge) {
                out.add("platOnEdge:${langTag(l)}=${session.platformText(p)}|${session.removePlatformTitle(p)}")
            }

            session.setNetworkMode(NetworkSessionEngine.NetworkToolMode.DEPOT)
            out.add("dep0:${langTag(l)}=${session.networkDraftText()}")
            session.tapNetwork(CatalogPlanPoint(50_000L, 25_000L), reach = 100L)
            out.add("depMiss:${langTag(l)}=${session.message?.text ?: "nil"}")
            session.setNetworkMode(NetworkSessionEngine.NetworkToolMode.PASSING_LOOP)
            out.add("loop0:${langTag(l)}=${session.networkDraftText()}")
        }

        val joined = out.joinToString("\n") + "\n"
        assertEquals("NetworkSession sweep line count", 246, out.size)
        assertEquals(
            "NetworkSession sweep SHA-256 must match unmodified Swift 6.4.4",
            "ea1ba1c2c2c43f9ca07117fdbfb61fbd09462647f0cf3a8bb70ea7a3935db2e0",
            sha256(joined),
        )
    }

    // endregion

    // region 5. SaveLibraryEngine deep unit tests (HeaderCache, HeldSave, atomic delete, scanner, SavedMap, NewsLog)

    @Test
    fun saveLibraryHeaderCacheAndHeldSaveAvoidRedundantReads() {
        val root = Files.createTempDirectory("save-cache-2203").toFile()
        try {
            val dir = File(root, "saves")
            val hdr = File(root, "headers")
            val lib = SaveLibraryEngine.SaveLibrary(directory = dir, headersDirectory = hdr)
            val w1 = newGameWorld()
            val t = 1_790_942_400.0
            val e1 = lib.save(w1, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = t)
            assertEquals(0, lib.headersRead)
            assertEquals(1, lib.entries().size)
            assertEquals(0, lib.headersRead)

            // Fresh library with same header cache directory reads 0 save files
            val lib2 = SaveLibraryEngine.SaveLibrary(directory = dir, headersDirectory = hdr)
            assertEquals(1, lib2.entries().size)
            assertEquals(0, lib2.headersRead)

            // Fresh library without header cache scans once, then hits memory cache
            val lib3 = SaveLibraryEngine.SaveLibrary(directory = dir)
            assertEquals(1, lib3.entries().size)
            assertEquals(1, lib3.headersRead)
            assertEquals(1, lib3.entries().size)
            assertEquals(1, lib3.headersRead)

            // HeldSave matches identical world bytes in 0 decodes even with different savedAt
            val e2 = lib.save(w1, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = t + 60.0)
            val h1 = SaveLibraryEngine.HeldSave(File(dir, e1.id))
            val h2 = SaveLibraryEngine.HeldSave(File(dir, e2.id))
            assertTrue(SaveLibraryEngine.holdSameGame(h1, h2))
            assertEquals(0, h1.decodes)
            assertEquals(0, h2.decodes)
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun saveLibraryAtomicDeleteRollbackAndTidyUpRestoreEverything() {
        val root = Files.createTempDirectory("save-del-2203").toFile()
        try {
            val dir = File(root, "saves")
            val lib = SaveLibraryEngine.SaveLibrary(directory = dir)
            val w1 = newGameWorld()
            val w2 = w1.deepCopy().also { unwrap(GameWorldOperationsEngine.buildStation(it, "S1", CatalogPlanPoint(2_048L, 2_048L))) }
            val t = 1_790_942_400.0
            val e1 = lib.save(w1, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = t, named = "First")
            val e2 = lib.save(w2, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = t + 60.0, named = "Second")

            // Fail move on e2: e1 must be rolled back completely
            lib.failingMoves.add(e2.id)
            val ex = assertThrows(SaveLibraryEngine.SaveLibraryException::class.java) {
                lib.delete(listOf(e1, e2))
            }
            assertEquals(SaveLibraryEngine.SaveError.FileSystem, ex.error)
            assertEquals(2, lib.entries().size)
            assertEquals("First", lib.entries().first { it.id == e1.id }.name)

            // Fail return on e1 during rollback: tidyUp on next entries() restores e1!
            lib.failingReturns.add(e1.id)
            assertThrows(SaveLibraryEngine.SaveLibraryException::class.java) {
                lib.delete(listOf(e1, e2))
            }
            assertFalse(File(dir, e1.id).exists())
            lib.failingMoves.clear()
            lib.failingReturns.clear()
            val restored = lib.entries()
            assertEquals(2, restored.size)
            assertTrue(File(dir, e1.id).exists())
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun saveLibraryStreamingScannerHandlesMultiChunkOutOfOrderAndLegacyMaps() {
        val root = Files.createTempDirectory("save-scan-2203").toFile()
        try {
            val dir = File(root, "saves")
            dir.mkdirs()
            val lib = SaveLibraryEngine.SaveLibrary(directory = dir)
            val w = newGameWorld()
            val baseBytes = SaveLibraryEngine.encode(w, atEpochSeconds = 1_790_942_400.0)
            val baseObj = MultiRegionJsonObject(MultiRegionJson.parse(baseBytes.decodeToString()))
            val gameObj = MultiRegionJsonObject(baseObj.value("game"))
            val worldStr = MultiRegionJson.encode(gameObj.value("world"))
            val summaryStr = MultiRegionJson.encode(baseObj.value("summary"))
            val filler = "新幹線🚉路線\\\"測試\\\"\\/".repeat(4_000)
            val reordered = """
                {
                  "app": "RailwayGame",
                  "extra": "$filler",
                  "game": {
                    "world": $worldStr,
                    "saveVersion": ${SavedGameEngine.CURRENT_VERSION}
                  },
                  "savedAt": "2026-10-02T12:00:30Z",
                  "row": "save-2026-10-02 120000.json",
                  "summary": $summaryStr
                }
            """.trimIndent()
            assertTrue(reordered.encodeToByteArray().size > 100_000)
            val autoFile = File(dir, "autosave.json")
            autoFile.writeBytes(reordered.encodeToByteArray())
            val listed = lib.entries().single()
            assertNull(listed.problem)
            assertEquals("save-2026-10-02 120000.json", listed.row)
            val map = lib.latestAutosave()!!.map.getOrThrow()
            assertEquals(w.bounds, map.bounds)

            // Truncated JSON rejected as NotASave
            autoFile.writeBytes(reordered.dropLast(4).encodeToByteArray())
            assertEquals(SaveLibraryEngine.SaveError.NotASave, lib.entries().single().problem)

            // Legacy pre-v6 map (occupied: []) accepted; duplicate map + bounds rejected as Damaged
            val legacyWorld = """{"clock":{"now":0,"speed":"paused","resumeSpeed":"normal"},"economy":{"balance":0,"costs":{"station":0,"track":0,"train":0,"car":0}},"stations":[],"trains":[],"nextStationID":1,"nextTrainID":1,"map":{"width":8,"height":4,"occupied":[]}}"""
            val legacySave = """{"app":"RailwayGame","savedAt":"2026-10-02T12:00:00Z","summary":$summaryStr,"game":{"saveVersion":5,"world":$legacyWorld}}"""
            autoFile.writeText(legacySave)
            val legacyMap = lib.latestAutosave()!!.map.getOrThrow()
            assertEquals(CatalogWorldBounds(8_192L, 4_096L), legacyMap.bounds)

            val dupWorld = """{"clock":{"now":0,"speed":"paused","resumeSpeed":"normal"},"economy":{"balance":0,"costs":{"station":0,"track":0,"train":0,"car":0}},"stations":[],"trains":[],"nextStationID":1,"nextTrainID":1,"bounds":{"width":8192,"height":4096},"map":{"width":8,"height":4,"occupied":[]}}"""
            autoFile.writeText("""{"app":"RailwayGame","savedAt":"2026-10-02T12:00:00Z","summary":$summaryStr,"game":{"saveVersion":5,"world":$dupWorld}}""")
            assertEquals(SaveLibraryEngine.SaveOutcome.Failure(SaveLibraryEngine.SaveError.Damaged), lib.latestAutosave()!!.map)

            // NewsLog partial damage recovery preserves highestCompanyTitle
            val damagedNews = """{"version":1,"items":[{"id":1,"day":0,"category":"unknownBad"}],"nextID":2,"readThrough":1,"highestCompanyTitle":"nationalCarrier"}"""
            val recovered = SaveLibraryEngine.NewsLogData.recovering(damagedNews.encodeToByteArray())
            assertEquals("nationalCarrier", recovered.highestCompanyTitle)
            assertTrue(recovered.items.isEmpty())
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun saveLibraryVersioningMoveRowAndKeepApartRules() {
        val root = Files.createTempDirectory("save-row-2203").toFile()
        try {
            val dir = File(root, "saves")
            val lib = SaveLibraryEngine.SaveLibrary(directory = dir)
            val w1 = newGameWorld()
            val w2 = w1.deepCopy().also { unwrap(GameWorldOperationsEngine.buildStation(it, "A", CatalogPlanPoint(2_048L, 2_048L))) }
            val t = 1_790_942_400.0
            val row1 = lib.save(w1, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = t)
            lib.keepBeforeReplacing(row1.id)
            assertEquals(1, lib.earlierVersions(row1).size)

            // moveRow transfers versions and rewrites autosave row pointer
            lib.save(w2, kind = SaveLibraryEngine.Kind.AUTOSAVE, atEpochSeconds = t + 30.0, row = row1.id)
            val row2 = lib.newRow(t + 60.0)
            lib.save(w1, kind = SaveLibraryEngine.Kind.MANUAL, atEpochSeconds = t + 60.0, row = row2)
            lib.moveRow(row1.id, row2)
            assertEquals(row2, lib.autosaves().single().row)
            assertEquals(1, lib.earlierVersions(lib.entries().first { it.id == row2 }).size)

            // keepLatestAutosaveApart stores autosave in its row without touching slots
            lib.keepLatestAutosaveApart()
            assertTrue(lib.autosaves().isEmpty())
            assertEquals(2, lib.earlierVersions(lib.entries().first { it.id == row2 }).size)

            // keepLatestAutosaveInSlot moves autosave.json to next slot
            lib.save(w2, kind = SaveLibraryEngine.Kind.AUTOSAVE, atEpochSeconds = t + 90.0)
            lib.keepLatestAutosaveInSlot()
            assertEquals(listOf("autosave-1.json"), lib.autosaves().map { it.id })
        } finally {
            root.deleteRecursively()
        }
    }

    // endregion

    // region 6. NetworkSessionEngine deep unit tests (curves, edgePlan, besideDistance, placement, memos)

    @Test
    fun networkSessionCurvesEdgePlanAndGeometryProblemsMatchSwift() {
        // Straight & same-point refusal
        val pA = CatalogPlanPoint(1_024L, 1_024L)
        val pB = CatalogPlanPoint(4_096L, 2_048L)
        assertEquals(TrackClearanceCurve.Straight, NetworkSessionEngine.curve(pA, null, pB, null))
        assertNull(NetworkSessionEngine.curve(pA, null, pA, null))

        // Exact cubic handles matching NetworkBuildingSessionTests
        assertEquals(
            TrackClearanceCurve.Cubic(CatalogPlanPoint(2_103L, 1_024L), CatalogPlanPoint(3_072L, 1_707L)),
            NetworkSessionEngine.curve(pA, WorldCoordPlanVector(5L, 0L), pB, null),
        )
        assertEquals(
            TrackClearanceCurve.Cubic(CatalogPlanPoint(2_048L, 1_365L), CatalogPlanPoint(4_096L, 969L)),
            NetworkSessionEngine.curve(pA, null, pB, WorldCoordPlanVector(0L, -3L)),
        )
        assertEquals(
            TrackClearanceCurve.Cubic(CatalogPlanPoint(2_103L, 1_024L), CatalogPlanPoint(4_096L, 969L)),
            NetworkSessionEngine.curve(pA, WorldCoordPlanVector(1L, 0L), pB, WorldCoordPlanVector(0L, -1L)),
        )

        // >90 deg refused, exact 90 deg allowed
        val origin = CatalogPlanPoint(0L, 0L)
        val target = CatalogPlanPoint(3_000L, 1_000L)
        assertNull(NetworkSessionEngine.curve(origin, WorldCoordPlanVector(-1L, 0L), target, null))
        assertNull(NetworkSessionEngine.curve(origin, WorldCoordPlanVector(-1L, 2L), target, null))
        assertNotNull(NetworkSessionEngine.curve(origin, WorldCoordPlanVector(-1L, 3L), target, null))

        // Levelled within 2 m (128 units) vs outside
        val base = WorldCoordinate(1_000L, 1_000L, 100L)
        assertEquals(100L, NetworkSessionEngine.levelled(WorldCoordinate(2_000L, 1_000L, 228L), base).z)
        assertEquals(229L, NetworkSessionEngine.levelled(WorldCoordinate(2_000L, 1_000L, 229L), base).z)

        // GeometryProblem all 4 cases
        val bounds = CatalogWorldBounds(10_000L, 10_000L)
        assertEquals(
            NetworkSessionEngine.GeometryProblem.SAME_SPOT,
            NetworkSessionEngine.geometryProblem(WorldCoordinate(100L, 100L, 0L), WorldCoordinate(100L, 100L, 64L), TrackClearanceCurve.Straight, bounds),
        )
        assertEquals(
            NetworkSessionEngine.GeometryProblem.OUTSIDE_MAP,
            NetworkSessionEngine.geometryProblem(WorldCoordinate(100L, 100L, 0L), WorldCoordinate(12_000L, 100L, 0L), TrackClearanceCurve.Straight, bounds),
        )
        assertEquals(
            NetworkSessionEngine.GeometryProblem.HEIGHT_GAP,
            NetworkSessionEngine.geometryProblem(WorldCoordinate(100L, 100L, 0L), WorldCoordinate(1_000L, 100L, 9_000L), TrackClearanceCurve.Straight, bounds),
        )
        assertEquals(
            NetworkSessionEngine.GeometryProblem.TOO_BENT,
            NetworkSessionEngine.geometryProblem(
                WorldCoordinate(1_000L, 1_000L, 0L),
                WorldCoordinate(2_000L, 1_000L, 0L),
                TrackClearanceCurve.Cubic(CatalogPlanPoint(1_000L, 1_000L), CatalogPlanPoint(1_500L, 1_000L)),
                bounds,
            ),
        )

        // MapScale precondition check
        assertThrows(IllegalArgumentException::class.java) {
            NetworkSessionEngine.worldPoint(10.0, 10.0, 0.0)
        }
        assertThrows(IllegalArgumentException::class.java) {
            NetworkSessionEngine.worldDistance(10.0, -1.0)
        }
    }

    @Test
    fun networkSessionBesideDistanceTrainPlacementAndMemoization() {
        val world = GameWorldEngine.GameWorld(
            bounds = CatalogWorldBounds(65_536L, 32_768L),
            economy = GameEconomy(balance = Money(100_000_000L)),
        )
        val n1 = unwrap(GameWorldOperationsEngine.buildTrackNode(world, WorldCoordinate(2_048L, 4_096L)))
        val n2 = unwrap(GameWorldOperationsEngine.buildTrackNode(world, WorldCoordinate(30_000L, 4_096L)))
        val e1 = unwrap(GameWorldOperationsEngine.buildTrackEdge(world, n1, n2))
        val st = unwrap(GameWorldOperationsEngine.buildStation(world, "Main", CatalogPlanPoint(10_000L, 4_096L)))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(world, st.id, e1, 4_000L, 12_000L))
        unwrap(GameWorldOperationsEngine.addTrackPlatform(world, st.id, e1, 14_000L, 16_000L))

        val platLong = world.network.platformsOn(e1)[0]
        // Interior beside point: 320 units south of platform middle
        assertEquals(320.0, NetworkSessionEngine.besideDistance(CatalogPlanPoint(10_000L, 4_416L), platLong, world)!!, 1e-6)
        // Past platform endpoint: must return null
        assertNull(NetworkSessionEngine.besideDistance(CatalogPlanPoint(2_500L, 4_416L), platLong, world))

        // Train platform ordering & compass heading placement
        val train = unwrap(GameWorldOperationsEngine.purchaseTrain(world, "T1"))
        unwrap(GameWorldOperationsEngine.setTrainCars(world, train.id, 4)) // length = 3072 -> fits 8000 platLong, not 2000 platShort
        val ordered = NetworkSessionEngine.platformsForTrain(GameWorldEngine.train(world, train.id)!!, st.id, world)
        assertEquals(listOf(8_000L, 2_000L), ordered.map { it.length })

        val placedEast = unwrap(NetworkSessionEngine.placeTrainAtStation(train.id, st.id, NetworkSessionEngine.CompassHeading.EAST, world))
        assertEquals(e1 to true, placedEast)
        assertEquals(12_000L, GameWorldEngine.train(world, train.id)!!.position!!.offset)

        unwrap(GameWorldOperationsEngine.unplaceTrain(world, train.id))
        val placedWest = unwrap(NetworkSessionEngine.placeTrainOnPlatform(train.id, platLong, NetworkSessionEngine.CompassHeading.WEST, world))
        assertEquals(e1 to false, placedWest)
        assertEquals(world.network.edge(e1)!!.length - 4_000L, GameWorldEngine.train(world, train.id)!!.position!!.offset)

        // Session preview memoization & platform addition / removal
        val session = NetworkSessionEngine.NetworkSession(world = world.deepCopy())
        session.tapNetwork(CatalogPlanPoint(4_096L, 12_000L), reach = 256L)
        session.tapNetwork(CatalogPlanPoint(12_288L, 12_000L), reach = 256L)
        assertNotNull(session.networkPreview)
        assertEquals(1, session.buildPreviewsWorkedOut)
        assertNotNull(session.networkPreview)
        assertEquals(1, session.buildPreviewsWorkedOut) // memoized!
        session.networkHeight = 512L
        assertNotNull(session.networkPreview)
        assertEquals(2, session.buildPreviewsWorkedOut) // invalidated!
    }

    // endregion

    // region 7. DisplayTextEngine extra rules (DisplayLanguage, selectionText, unknown TrainType, Swift quirk pins)

    @Test
    fun displayTextLanguageParsingSelectionPriorityAndUnknownTrainType() {
        assertEquals(DisplayTextEngine.DisplayLanguage.TRADITIONAL_CHINESE, DisplayTextEngine.DisplayLanguage.fromLocalization("zh-Hant-TW"))
        assertEquals(DisplayTextEngine.DisplayLanguage.TRADITIONAL_CHINESE, DisplayTextEngine.DisplayLanguage.fromLocalization("ZH_HK"))
        assertEquals(DisplayTextEngine.DisplayLanguage.JAPANESE, DisplayTextEngine.DisplayLanguage.fromLocalization("ja-JP"))
        assertEquals(DisplayTextEngine.DisplayLanguage.ENGLISH, DisplayTextEngine.DisplayLanguage.fromLocalization("en-US"))
        assertEquals(DisplayTextEngine.DisplayLanguage.ENGLISH, DisplayTextEngine.DisplayLanguage.fromLocalization("fr"))
        assertEquals(DisplayTextEngine.DisplayLanguage.ENGLISH, DisplayTextEngine.DisplayLanguage.JAPANESE.base)
        assertEquals(DisplayTextEngine.DisplayLanguage.TRADITIONAL_CHINESE, DisplayTextEngine.DisplayLanguage.TRADITIONAL_CHINESE.base)

        val world = newGameWorld()
        val st = unwrap(GameWorldOperationsEngine.buildStation(world, "Taipei", CatalogPlanPoint(2_048L, 2_048L)))
        assertEquals(
            "Station · Taipei\nLine 1: 42 waiting",
            DisplayTextEngine.selectionText(
                world = world,
                language = DisplayTextEngine.DisplayLanguage.ENGLISH,
                selectedStation = st,
                tappedTrainID = TrainID(1L),
                waitingLines = { listOf("Line 1: 42 waiting") },
                trainSummary = { "Train 1" },
            ),
        )
        assertEquals(
            "Train 1",
            DisplayTextEngine.selectionText(
                world = world,
                language = DisplayTextEngine.DisplayLanguage.ENGLISH,
                tappedTrainID = TrainID(1L),
                selectedBuildingID = 5L,
                trainSummary = { "Train 1" },
                buildingInspectorText = { "Building 5" },
            ),
        )
        assertEquals(
            "Building 5",
            DisplayTextEngine.selectionText(
                world = world,
                language = DisplayTextEngine.DisplayLanguage.ENGLISH,
                selectedBuildingID = 5L,
                selectedTrackEdge = TrackEdgeID.edge(1L),
                buildingInspectorText = { "Building 5" },
                trackInspectionText = { "Edge 1" },
            ),
        )
        assertEquals(
            "Edge 1",
            DisplayTextEngine.selectionText(
                world = world,
                language = DisplayTextEngine.DisplayLanguage.ENGLISH,
                selectedTrackEdge = TrackEdgeID.edge(1L),
                trackInspectionText = { "Edge 1" },
            ),
        )
        assertNull(DisplayTextEngine.selectionText(world, DisplayTextEngine.DisplayLanguage.ENGLISH))

        assertThrows(IllegalStateException::class.java) {
            DisplayTextEngine.trainTypeTitleByCode("UNKNOWN_CODE", DisplayTextEngine.DisplayLanguage.ENGLISH)
        }
    }

    // endregion
}

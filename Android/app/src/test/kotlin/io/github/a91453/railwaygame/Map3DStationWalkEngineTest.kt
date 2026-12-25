package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.roundToLong
import io.github.a91453.railwaygame.Map3DStationWalkEngine as Engine
import io.github.a91453.railwaygame.Map3DStationWalkRegistry as Spec

/**
 * Decision 2071: Android 1:1 parity tests for [Map3DStationWalkRegistry] and
 * [Map3DStationWalkEngine], locking every constant, enum, sine table, 16 worked
 * cases, and FNV-1a 64-bit digest directly against the Swift source files, plus
 * verifying Minquan West 3-route parity against [StationCutaway.Plan.MINQUAN_WEST]
 * and running the 10,000 random tap-to-move stress test.
 */
class Map3DStationWalkEngineTest {

    // Registry & constants

    @Test
    fun registryHoldsTogether() {
        assertEquals(emptyList<String>(), Spec.problems())
        assertEquals(45, Spec.CONSTANTS.size)
        assertEquals(45, Spec.CONSTANTS.map { it.name }.toSet().size)
        assertEquals(Map3DStationCrowdFlowRegistry.YELLOW_LINE_SETBACK_MM.toLong(), Spec.YELLOW_LINE_SETBACK_MM)
        assertEquals(800L, Spec.YELLOW_LINE_SETBACK_MM)
        assertEquals(Map3DCameraFollowClippingRegistry.GLIDE_DAMPING_GAIN_PERMILLE, Spec.BOOM_RELEASE_GAIN_PERMILLE)
        assertEquals(2_500L, Spec.BOOM_RELEASE_GAIN_PERMILLE)
        assertEquals(Map3DCameraFollowClippingRegistry.MAX_YAW_RATE_DECIDEG_PER_SEC, Spec.STICK_YAW_RATE_DECIDEG_PER_SEC)
        assertEquals(listOf(2_700L, 4_100L, 6_000L), Spec.OVER_SHOULDER_BOOM_PRESETS_MM)
        assertEquals(1_600L, Spec.FIRST_PERSON_EYE_HEIGHT_MM)
        assertEquals(1_600L, Spec.WALK_SPEED_MM_PER_SEC)
        assertEquals(3_000L, Spec.FAST_WALK_SPEED_MM_PER_SEC)
        assertEquals(listOf("GL", "1F", "B1", "B2", "B3"), Spec.MINQUAN_WEST_LAYOUT.zones.map { it.storeyCode })
        assertEquals(3, Spec.MINQUAN_WEST_LAYOUT.guidedRoutes.size)
        assertEquals(16, Spec.CASES.size)
        assertEquals((1..16).map { if (it < 10) "W0$it" else "W$it" }, Spec.CASES.map { it.id })
        assertTrue(Spec.pendingConstants.isNotEmpty())
        assertTrue(Spec.pendingConstants.all { it.provenance == Map3DStationWalkProvenance.GAME_DEFAULT })
    }

    @Test
    fun brokenRegistryAndMismatchesAreReported() {
        val dupConst = Spec.CONSTANTS + Spec.CONSTANTS.first()
        assertEquals(listOf("duplicate constant walkSpeedMmPerSec"), Spec.problems(constants = dupConst))
        val badCases = Spec.CASES.dropLast(1)
        assertEquals(listOf("15 cases, not 16"), Spec.problems(cases = badCases))
        val badLine = Spec.CASES.mapIndexed { idx, item ->
            if (idx == 0) item.copy(expectedLine = "W01 wrong") else item
        }
        val mismatches = Engine.mismatches(cases = badLine)
        assertTrue(mismatches.any { it.startsWith("W01 wrong / W01 ") })
        assertEquals(emptyList<String>(), Engine.mismatches())
    }

    // Pure integer math

    @Test
    fun integerSqrtAndTrigPrecision() {
        assertEquals(0L, Engine.isqrt(-5L))
        assertEquals(0L, Engine.isqrt(0L))
        assertEquals(1L, Engine.isqrt(1L))
        assertEquals(1L, Engine.isqrt(3L))
        assertEquals(2L, Engine.isqrt(4L))
        assertEquals(1_000L, Engine.isqrt(1_000_000L))
        assertEquals(3_037_000_499L, Engine.isqrt(Long.MAX_VALUE))

        assertEquals(0L, Engine.sinScaled(0L))
        assertEquals(10_000L, Engine.cosScaled(0L))
        assertEquals(10_000L, Engine.sinScaled(900L))
        assertEquals(0L, Engine.cosScaled(900L))
        assertEquals(0L, Engine.sinScaled(1_800L))
        assertEquals(-10_000L, Engine.cosScaled(1_800L))
        assertEquals(-10_000L, Engine.sinScaled(2_700L))
        assertEquals(0L, Engine.cosScaled(2_700L))
        assertEquals(-10_000L, Engine.sinScaled(-900L))
        assertEquals(5_000L, Engine.sinScaled(300L))
        assertEquals(5_000L, Engine.cosScaled(600L))

        assertEquals(0L, Engine.atan2Decideg(0L, 0L))
        assertEquals(0L, Engine.atan2Decideg(0L, -100L))
        assertEquals(450L, Engine.atan2Decideg(100L, -100L))
        assertEquals(900L, Engine.atan2Decideg(100L, 0L))
        assertEquals(1_350L, Engine.atan2Decideg(100L, 100L))
        assertEquals(1_800L, Engine.atan2Decideg(0L, 100L))
        assertEquals(2_250L, Engine.atan2Decideg(-100L, 100L))
        assertEquals(2_700L, Engine.atan2Decideg(-100L, 0L))
        assertEquals(3_150L, Engine.atan2Decideg(-100L, -100L))
        assertEquals(450L, Engine.atan2Decideg(500_000_000_000L, -500_000_000_000L))
        assertTrue(
            Engine.distanceXZMm(
                Map3DWalkPointXZMm(0L, 0L),
                Map3DWalkPointXZMm(3_000_000_000L, 4_000_000_000L),
            ) > 4_999_000_000L,
        )
    }

    // Outdoor platform generation & yellow-line enforcement

    @Test
    fun outdoorPlatformGenerationAndYellowLineSetback() {
        val island = Engine.generateOutdoorPlatformZone(Spec.OUTDOOR_ISLAND_120X9_SPEC)!!
        assertEquals("PLAT", island.storeyCode)
        assertTrue(island.isPlatform)
        assertEquals(800L, island.yellowLineSetbackMm)
        assertEquals(-3_700L, island.polygonMm.minOf { it.xMm })
        assertEquals(3_700L, island.polygonMm.maxOf { it.xMm })
        assertEquals(-59_700L, island.polygonMm.minOf { it.zMm })
        assertEquals(59_700L, island.polygonMm.maxOf { it.zMm })

        val tapEast = Engine.clampPointToZone(Map3DWalkPointXZMm(4_450L, 0L), island)
        assertTrue(tapEast.clampedToBoundary)
        assertEquals(Map3DWalkPointXZMm(3_700L, 0L), tapEast.point)

        val sideSpec = Map3DOutdoorPlatformSpec(
            zoneID = "side-test", centerXMm = 0L, centerZMm = 0L, floorYMm = 1_150L, clearanceHeightMm = 10_000L,
            lengthMm = 60_000L, widthMm = 4_000L, headingDecideg = 0L, isIslandPlatform = false,
        )
        val side = Engine.generateOutdoorPlatformZone(sideSpec)!!
        assertEquals(-1_700L, side.polygonMm.minOf { it.xMm })
        assertEquals(1_200L, side.polygonMm.maxOf { it.xMm })

        for (heading in listOf(0L, 350L, 900L, 1_350L, 2_100L, 3_250L)) {
            val zone = Engine.generateOutdoorPlatformZone(
                Map3DOutdoorPlatformSpec(
                    zoneID = "rot-$heading", centerXMm = 5_000L, centerZMm = -3_000L, floorYMm = 1_150L,
                    clearanceHeightMm = 10_000L, lengthMm = 50_000L, widthMm = 6_000L,
                    headingDecideg = heading, isIslandPlatform = true,
                ),
            )!!
            assertTrue("heading $heading", Engine.isWalkable(Map3DWalkPointXZMm(5_000L, -3_000L), zone))
        }

        assertNull(
            Engine.generateOutdoorPlatformZone(
                Map3DOutdoorPlatformSpec("narrow-island", 0L, 0L, 1_150L, 10_000L, 80_000L, 2_199L, 0L, true),
            ),
        )
        assertNotNull(
            Engine.generateOutdoorPlatformZone(
                Map3DOutdoorPlatformSpec("min-island", 0L, 0L, 1_150L, 10_000L, 80_000L, 2_200L, 0L, true),
            ),
        )
        assertNull(
            Engine.generateOutdoorPlatformZone(
                Map3DOutdoorPlatformSpec("narrow-side", 0L, 0L, 1_150L, 10_000L, 80_000L, 1_699L, 0L, false),
            ),
        )
    }

    // Minquan West 5-storey & 3-route parity against StationCutaway.Plan.MINQUAN_WEST

    @Test
    fun minquanWestMatchesStationCutawayRoutesWithinTwoPercent() {
        val cutaway = StationCutaway.Plan.MINQUAN_WEST
        val walkLayout = Spec.MINQUAN_WEST_LAYOUT

        assertEquals(cutaway.storeys.size, walkLayout.zones.size)
        assertEquals(cutaway.storeys.map { it.id.code }, walkLayout.zones.map { it.storeyCode })
        for ((zone, storey) in walkLayout.zones.zip(cutaway.storeys)) {
            assertEquals(zone.storeyCode, (storey.floor * 1_000f).roundToLong(), zone.floorYMm)
        }

        assertEquals(cutaway.routes.size, walkLayout.guidedRoutes.size)
        for ((walkRoute, cutawayRoute) in walkLayout.guidedRoutes.zip(cutaway.routes)) {
            val metrics = Engine.routeMetrics(walkRoute)
            val cutawayLevelMm = (cutawayRoute.levelMetres * 1_000f).roundToLong()
            val cutawayClimbMm = (cutawayRoute.climbMetres * 1_000f).roundToLong()
            val maxAllowedDiffMm = cutawayLevelMm * Spec.ROUTE_LENGTH_TOLERANCE_PERMILLE / Spec.PERMILLE_SCALE
            assertTrue(
                "${walkRoute.id}: ${metrics.levelLengthMm} vs $cutawayLevelMm (> 2%)",
                abs(metrics.levelLengthMm - cutawayLevelMm) <= maxAllowedDiffMm,
            )
            assertTrue(walkRoute.id, abs(metrics.climbLengthMm - cutawayClimbMm) <= 10L)
            assertEquals(walkRoute.id, cutawayRoute.isStepFree, metrics.isStepFree)

            for ((i, wp) in walkRoute.waypoints.withIndex()) {
                val zone = walkLayout.zoneForStorey(wp.storeyCode)!!
                val pt = Map3DWalkPointXZMm(wp.xMm, wp.zMm)
                assertTrue("${walkRoute.id}[$i] outside ${zone.id}", Engine.isWalkable(pt, zone))
                if (i > 0 && walkRoute.waypoints[i - 1].storeyCode == wp.storeyCode) {
                    val prev = Map3DWalkPointXZMm(walkRoute.waypoints[i - 1].xMm, walkRoute.waypoints[i - 1].zMm)
                    assertTrue("${walkRoute.id} leg ${i - 1}->$i", Engine.segmentStaysWalkable(prev, pt, zone))
                }
            }
        }
    }

    // Slide-Clamp on rotated, concave, and pillar zones

    @Test
    fun slideClampAlongDiagonalConcaveAndObstacles() {
        val layout = Spec.MINQUAN_WEST_LAYOUT
        val b1 = layout.zoneForStorey("B1")!!
        val b1Start = Engine.clampPointToZone(Map3DWalkPointXZMm(2_000L, 45_000L), b1).point
        val b1Slide = Engine.resolveSlideMove(b1Start, Map3DWalkPointXZMm(b1Start.xMm + 500L, b1Start.zMm + 500L), b1)
        assertTrue(b1Slide.clampedToBoundary)
        assertTrue(Engine.isWalkable(b1Slide.point, b1))

        val b2 = layout.zoneForStorey("B2")!!
        val concaveStart = Map3DWalkPointXZMm(3_500L, 25_000L)
        val concaveDesired = Map3DWalkPointXZMm(25_000L, 8_000L)
        assertFalse(Engine.segmentStaysWalkable(concaveStart, concaveDesired, b2))
        val concaveMove = Engine.resolveSlideMove(concaveStart, concaveDesired, b2)
        assertTrue(concaveMove.clampedToBoundary)
        assertTrue(Engine.isWalkable(concaveMove.point, b2))
        assertTrue(Engine.segmentStaysWalkable(concaveStart, concaveMove.point, b2))

        val pillarStart = Map3DWalkPointXZMm(27_950L, -20_500L)
        val pillarPush = Engine.resolveSlideMove(pillarStart, Map3DWalkPointXZMm(28_250L, -20_100L), b2)
        assertTrue(pillarPush.blockedByObstacle)
        assertTrue(Engine.isWalkable(pillarPush.point, b2))
        assertTrue(pillarPush.point.xMm < 28_000L)
        assertTrue("should slide along pillar face", pillarPush.point.zMm > pillarStart.zMm)
    }

    // Dual-stick, vertical connectors, guided route & Reduce Motion

    @Test
    fun dualStickDeadzoneSprintAndLookRateLimits() {
        val layout = Spec.MINQUAN_WEST_LAYOUT
        val base = Engine.enterStation(
            layout = layout, storeyCode = "B3", startXZMm = Map3DWalkPointXZMm(14_000L, -2_000L),
            headingDecideg = 900L, cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
            boomPresetIndex = 1L, currentGameSpeed = 1L,
        )
        val dead = Engine.step(
            base,
            Map3DStationWalkCommand(dtMs = 100L, inputMode = Map3DStationWalkInputMode.DUAL_STICK, moveStickYPermille = 120L),
            layout,
        )
        assertEquals(0L, dead.movedDistanceMm)
        assertFalse(dead.state.isFastWalking)

        val walk = Engine.step(
            base,
            Map3DStationWalkCommand(dtMs = 100L, inputMode = Map3DStationWalkInputMode.DUAL_STICK, moveStickYPermille = 1_000L),
            layout,
        )
        assertEquals(160L, walk.movedDistanceMm)
        assertFalse(walk.state.isFastWalking)

        val sprint = Engine.step(
            base,
            Map3DStationWalkCommand(
                dtMs = 100L, inputMode = Map3DStationWalkInputMode.DUAL_STICK, moveStickYPermille = 1_351L,
                lookYawDeltaDecideg = -500L, lookPitchDeltaDecideg = -500L,
            ),
            layout,
        )
        assertTrue(sprint.state.isFastWalking)
        // Heading turns to 81.0 deg before stepping 300 mm diagonally -> floor Euclidean distance 299 mm.
        assertEquals(299L, sprint.movedDistanceMm)
        assertEquals(810L, sprint.state.headingDecideg)
        assertEquals(80L, sprint.state.pitchDecideg)
    }

    @Test
    fun verticalConnectorsAndGuidedRoutes() {
        val layout = Spec.MINQUAN_WEST_LAYOUT
        val at1F = Engine.enterStation(layout, storeyCode = "1F", startXZMm = Map3DWalkPointXZMm(-11_805L, 80_624L))
        val downB2 = Engine.step(
            at1F,
            Map3DStationWalkCommand(dtMs = 16L, requestedConnectorID = "conn-1f-b2-escalator"),
            layout,
        )
        assertEquals("B2", downB2.state.storeyCode)
        assertEquals("conn-1f-b2-escalator", downB2.usedConnectorID)
        assertEquals(false, downB2.accessibilityEvent?.isStepFree)

        val route = layout.route("exit10-to-red")!!
        val keyStops = Engine.guidedKeyStopIndices(route)
        assertEquals(listOf(0, 1, 2, 4, 8, 9, 10, 11, 12), keyStops)
        var jumpState = Engine.enterStation(
            layout, storeyCode = "GL", startXZMm = Map3DWalkPointXZMm(77_000L, -30_000L), reduceMotion = true,
        ).copy(activeRouteID = route.id, activeRouteWaypointIndex = 0L)
        repeat(keyStops.size) {
            val res = Engine.step(
                jumpState,
                Map3DStationWalkCommand(
                    dtMs = 16L, inputMode = Map3DStationWalkInputMode.GUIDED_ROUTE,
                    guidedRouteID = route.id, advanceKeyStop = true, reduceMotion = true,
                ),
                layout,
            )
            jumpState = res.state
            assertTrue(Engine.isWalkable(Map3DWalkPointXZMm(jumpState.xMm, jumpState.zMm), layout.zoneForStorey(jumpState.storeyCode)!!))
        }
        assertEquals("B1", jumpState.storeyCode)
        assertEquals((route.waypoints.size - 1).toLong(), jumpState.activeRouteWaypointIndex)
    }

    // 5-ray anti-clipping camera, asymmetric damping, avatar fade, first-person & trilingual strings

    @Test
    fun allFiveRaysPullBackAsymmetricDampingAndAvatarFade() {
        val state = Engine.enterStation(
            Spec.MINQUAN_WEST_LAYOUT, storeyCode = "B2", startXZMm = Map3DWalkPointXZMm(0L, 0L),
            headingDecideg = 0L, cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE, boomPresetIndex = 1L,
        ).copy(pitchDecideg = 0L)
        val blockers = listOf(
            "center" to Map3DWalkBox3DMm("c", 360L, 400L, -10_570L, -10_530L, 1_500L, 1_700L),
            "left" to Map3DWalkBox3DMm("l", 110L, 150L, -10_570L, -10_530L, 1_500L, 1_700L),
            "right" to Map3DWalkBox3DMm("r", 610L, 650L, -10_570L, -10_530L, 1_500L, 1_700L),
            "up" to Map3DWalkBox3DMm("u", 360L, 400L, -10_370L, -10_330L, 1_500L, 1_700L),
            "down" to Map3DWalkBox3DMm("d", 360L, 400L, -10_720L, -10_680L, 1_500L, 1_700L),
        )
        for ((label, box) in blockers) {
            val cam = Engine.resolveCamera(state, null, listOf(box), 16L)
            assertEquals("ray $label hit", 1_500L, cam.nearestRayHitMm)
            assertEquals("ray $label boom", 1_250L, cam.resolvedBoomMm)
            assertTrue("ray $label pullIn", cam.pullInTriggered)
        }

        var releaseState = state.copy(currentBoomMm = 600L)
        var frames = 0
        while (releaseState.currentBoomMm < Spec.OVER_SHOULDER_BOOM_MEDIUM_MM && frames < 400) {
            val cam = Engine.resolveCamera(releaseState, null, emptyList(), 16L)
            assertFalse(cam.pullInTriggered)
            assertTrue(cam.resolvedBoomMm > releaseState.currentBoomMm)
            releaseState = releaseState.copy(currentBoomMm = cam.resolvedBoomMm)
            frames += 1
        }
        assertEquals(Spec.OVER_SHOULDER_BOOM_MEDIUM_MM, releaseState.currentBoomMm)
        assertTrue(frames > 10)

        assertEquals(1_000L, Engine.avatarOpacityPermille(900L, Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE))
        assertEquals(500L, Engine.avatarOpacityPermille(725L, Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE))
        assertEquals(142L, Engine.avatarOpacityPermille(600L, Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE))
        assertEquals(0L, Engine.avatarOpacityPermille(550L, Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE))
        assertEquals(0L, Engine.avatarOpacityPermille(4_100L, Map3DStationWalkCameraMode.FIRST_PERSON_1600_MM))

        assertEquals(0L, Engine.cyclingBoomPreset(Engine.cyclingBoomPreset(state)).boomPresetIndex)
        assertEquals(Map3DStationWalkShoulderSide.LEFT, Engine.togglingShoulderSide(state).shoulderSide)
        assertEquals(0L, Engine.withCameraMode(Map3DStationWalkCameraMode.FIRST_PERSON_1600_MM, state).currentBoomMm)
    }

    @Test
    fun trilingualAccessibilityStringsAreDistinctAndNonEmpty() {
        for (mode in Map3DStationWalkInputMode.entries) {
            val texts = Map3DStationWalkLanguage.entries.map { Engine.inputModeHint(mode, it) }
            assertEquals(mode.rawValue, 3, texts.toSet().size)
            assertTrue(texts.all { it.isNotEmpty() })
        }
        for (mode in Map3DStationWalkCameraMode.entries) {
            val texts = Map3DStationWalkLanguage.entries.map { Engine.cameraModeHint(mode, it) }
            assertEquals(mode.rawValue, 3, texts.toSet().size)
        }
        val event = Map3DStationWalkAnnouncement(
            kind = Map3DStationWalkAnnouncementKind.CLAMPED_AT_BOUNDARY,
            storeyCode = "B1",
            targetLabelKey = "",
            distanceM = 0L,
            isPlatform = true,
            isStepFree = true,
        )
        val texts = Map3DStationWalkLanguage.entries.map { Engine.accessibilityText(event, it) }
        assertEquals(3, texts.toSet().size)
    }

    // 16 cross-platform worked cases & FNV-1a 64-bit digest pin

    @Test
    fun workedCasesAndFNV1aDigestMatchPin() {
        assertEquals(emptyList<String>(), Engine.mismatches())
        assertEquals(Spec.CASES.map { it.expectedLine }, Engine.allLines())
        assertEquals(Spec.STANDARD_CASES_DIGEST_FNV1A64, Engine.computedCasesDigestFNV1a64())
        assertEquals("f10fd67fe11a6304", Engine.hex16(Engine.computedCasesDigestFNV1a64()))
    }

    // 10,000 random tap-to-move stress test matching Swift FNV-1a 64-bit digest bit for bit

    @Test
    fun tenThousandRandomTapStressZeroViolationsAndMatchesSwiftDigest() {
        var rngState = 2_071uL
        fun next(bound: Long): Long {
            rngState = rngState * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((rngState shr 33) % bound.toULong()).toLong()
        }

        val layout = Spec.MINQUAN_WEST_LAYOUT
        val outdoorLayout = Engine.generateOutdoorPlatformLayout(Spec.OUTDOOR_ISLAND_120X9_SPEC)!!
        val states = (layout.zones.map { Engine.enterStation(layout, storeyCode = it.storeyCode) } +
            Engine.enterStation(outdoorLayout, storeyCode = "PLAT")).toMutableList()

        var hash = 0xcbf2_9ce4_8422_2325uL
        for (i in 0 until 10_000) {
            val idx = i % states.size
            val isOutdoor = idx == states.size - 1
            val activeLayout = if (isOutdoor) outdoorLayout else layout
            val zone = activeLayout.zoneForStorey(states[idx].storeyCode)!!
            val cmd = Map3DStationWalkCommand(
                dtMs = 16L + next(85L),
                inputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                tapTargetXZMm = Map3DWalkPointXZMm(next(300_000L) - 150_000L, next(300_000L) - 100_000L),
                tapFastWalk = next(2L) == 1L,
                lookYawDeltaDecideg = next(401L) - 200L,
                lookPitchDeltaDecideg = next(121L) - 60L,
                reduceMotion = next(5L) == 0L,
            )
            val res = Engine.step(states[idx], cmd, activeLayout)
            states[idx] = res.state
            val pt = Map3DWalkPointXZMm(res.state.xMm, res.state.zMm)

            assertTrue("wall clip at $i on ${zone.id}", Engine.isPointInPolygon(pt, zone.polygonMm))
            for (box in zone.obstaclesMm) {
                assertFalse("obstacle hit at $i on ${box.id}", Engine.isPointInsideObstacle(pt, box))
            }
            assertEquals("fall at $i on ${zone.id}", zone.floorYMm, res.state.yMm)
            if (isOutdoor) assertTrue("outdoor yellow line at $i", abs(pt.xMm) <= 3_700L)
            if (zone.storeyCode == "B3") assertTrue("B3 yellow line at $i", pt.zMm in -9_200L..5_200L)
            if (zone.storeyCode == "B1") {
                val acrossScaled = (pt.xMm + 19_000L) * 9_336L - (pt.zMm - 15_000L) * 3_584L
                assertTrue("B1 yellow line at $i", abs(acrossScaled) <= 48_050_000L)
            }
            val rec = "${res.state.storeyCode},${res.state.xMm},${res.state.yMm},${res.state.zMm}," +
                "${res.state.headingDecideg},${res.camera.resolvedBoomMm},${res.camera.avatarOpacityPermille}\n"
            for (b in rec.encodeToByteArray()) {
                hash = (hash xor (b.toInt() and 0xff).toULong()) * 0x0000_0100_0000_01b3uL
            }
        }
        assertEquals("57afbc62e0712aaa", Engine.hex16(hash))
    }

    // Cross-platform Swift source lock (reads Swift files directly!)

    private fun swiftSource(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText().replace(Regex("//.*"), "")

    private val swiftSpec: String by lazy { swiftSource("Map3DStationWalkSpec.swift") }

    private fun kotlinConstName(swift: String): String = swift
        .replace(Regex("(?<=[a-z])(?=[A-Z])"), "_")
        .replace(Regex("(?<=[a-z])(?=[0-9])(?!9\\b)"), "_")
        .replace(Regex("(?<=[0-9])(?=[A-Z])"), "_")
        .uppercase()

    @Test
    fun everySwiftConstantAndDigestPinMatchesKotlinByteForByte() {
        val swiftConstants = Regex("""public static let (\w+) = (-?[\d_]+)\n""").findAll(swiftSpec)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        assertEquals(45, swiftConstants.size)

        val kotlinConstants = Spec::class.java.declaredFields
            .filter { it.type == Long::class.javaPrimitiveType && it.name != "STANDARD_CASES_DIGEST_FNV1A64" }
            .associate { it.name to it.getLong(null) }
        assertEquals(swiftConstants.mapKeys { kotlinConstName(it.key) }, kotlinConstants)
        assertEquals(swiftConstants, Spec.CONSTANTS.associate { it.name to it.value })

        val swiftDigestHex = Regex("""public static let standardCasesDigestFNV1a64: UInt64 = 0x([0-9a-fA-F_]+)""")
            .find(swiftSpec)!!.groupValues[1].replace("_", "").lowercase()
        assertEquals(swiftDigestHex, Engine.hex16(Spec.STANDARD_CASES_DIGEST_FNV1A64))
        assertEquals(swiftDigestHex, Engine.hex16(Engine.computedCasesDigestFNV1a64()))
    }

    @Test
    fun swiftSinQuarterTableAndAll16ExpectedLinesMatchKotlinByteForByte() {
        val sinBlock = Regex("""public static let sinQuarterTable: \[Int] = \[\n(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL)
            .find(swiftSpec)!!.groupValues[1]
        val swiftSin = Regex("""\d[\d_]*""").findAll(sinBlock).map { it.value.replace("_", "").toLong() }.toList()
        assertEquals(91, swiftSin.size)
        assertEquals(swiftSin, Spec.SIN_QUARTER_TABLE)

        val swiftExpectedLines = Regex("""expectedLine: "([^"]+)"""").findAll(swiftSpec)
            .map { it.groupValues[1] }.toList()
        assertEquals(16, swiftExpectedLines.size)
        assertEquals(swiftExpectedLines, Spec.CASES.map { it.expectedLine })
        assertEquals(swiftExpectedLines, Engine.allLines())
        assertEquals(
            Engine.hex16(Engine.fnv1a64(swiftExpectedLines.joinToString("\n"))),
            Engine.hex16(Engine.computedCasesDigestFNV1a64()),
        )
    }

    @Test
    fun swiftEnumsMatchKotlinEnumsInOrder() {
        val kotlinEnums = listOf(
            Map3DStationWalkCameraMode.entries,
            Map3DStationWalkInputMode.entries,
            Map3DStationWalkShoulderSide.entries,
            Map3DStationWalkLanguage.entries,
            Map3DStationWalkProvenance.entries,
            Map3DStationWalkUnit.entries,
            Map3DVerticalConnectorKind.entries,
            Map3DWalkRouteWaypointKind.entries,
            Map3DStationWalkAnnouncementKind.entries,
            Map3DStationWalkCaseStation.entries,
        ).associate { entries ->
            entries.first().javaClass.simpleName to entries.map {
                val raw = it.javaClass.getMethod("getRawValue").invoke(it) as String
                raw to it.name
            }
        }
        val swiftEnums = Regex("""public enum (\w+): String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL)
            .findAll(swiftSpec)
            .associate { match ->
                val name = match.groupValues[1]
                val cases = Regex("""(?m)^ {4}case (\w+)$""").findAll(match.groupValues[2])
                    .map { it.groupValues[1] }
                    .map { it to kotlinConstName(it) }
                    .toList()
                name to cases
            }
        assertEquals(10, swiftEnums.size)
        assertEquals(swiftEnums, kotlinEnums)
    }

    @Test
    fun bothKotlinFilesArePureIntegerWithoutPlatformImports() {
        for (name in listOf("Map3DStationWalkSpec.kt", "Map3DStationWalkEngine.kt")) {
            val code = StringsAndWiringTestSources.source(name)
                .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "")
                .replace(Regex("\"[^\"]*\""), "\"\"")
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            val allowed = listOf("kotlin.math.", "io.github.a91453.railwaygame.Map3D")
            assertTrue("$name imports $imports", imports.all { imp -> allowed.any(imp::startsWith) })
            assertFalse("$name has floating-point", Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|\d[fF]\b""").containsMatchIn(code))
            assertFalse("$name names platform type", Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(code))
        }
    }
}

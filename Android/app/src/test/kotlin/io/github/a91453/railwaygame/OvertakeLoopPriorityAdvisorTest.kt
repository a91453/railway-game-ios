package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1727: the overtaking advisor ported from iOS
 * `OvertakeLoopPriorityAdvisor` (decision 1632) and its engine (decision
 * 1545). The engine is held to the sixteen audit cases of
 * `OvertakeLoopPrioritySpec.swift` and their pinned digest; the Android
 * pairing to trains placed along a three-stop corridor.
 */
class OvertakeLoopPriorityAdvisorTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE

    private data class AuditCase(val id: String, val input: OvertakeEvaluationInput, val expected: String)

    /** `OvertakeLoopPrioritySpec.standardAuditCases`, field for field. */
    private val auditCases = listOf(
        AuditCase(
            "C01",
            OvertakeEvaluationInput(
                "C01", "JR-Tokaido-Kyoto", TrainServiceClass.LOCAL, TrainServiceClass.EXPRESS,
                140, 7_500, 420, 270, 65, 100,
                40, 120, 45, 30, 30,
                true, 45, true, 0, 0,
                StationRefugeProfile("JP-JRW-TAKATSUKI", "高槻", 4, 2, 0, 2, 0, 260, true, false),
                null,
            ),
            "status=okTimedTransferRefuge|action=timedTransferRefuge|hold=145|margin=-215|flags=crossPlatformTransferGuaranteed",
        ),
        AuditCase(
            "C02",
            OvertakeEvaluationInput(
                "C02", "JR-Tokaido-Kyoto", TrainServiceClass.LOCAL, TrainServiceClass.EXPRESS,
                140, 7_500, 420, 270, 65, 100,
                -20, 120, 45, 30, 30,
                true, 45, true, 0, 0,
                StationRefugeProfile("JP-JRW-TAKATSUKI", "高槻", 4, 2, 0, 2, 0, 260, true, false),
                null,
            ),
            "status=degradedTransferBrokenToPassRefuge|action=passThroughRefuge|hold=85|margin=-275|flags=timedTransferBroken",
        ),
        AuditCase(
            "C03",
            OvertakeEvaluationInput(
                "C03", "JR-Tokaido-Kobe", TrainServiceClass.LOCAL, TrainServiceClass.EXPRESS,
                140, 6_000, 360, 240, 60, 90,
                330, 120, 45, 30, 30,
                false, 0, false, 0, 0,
                StationRefugeProfile("JP-JRW-ASHIYA", "蘆屋", 4, 2, 0, 2, 0, 260, true, false),
                null,
            ),
            "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=60|flags=none",
        ),
        AuditCase(
            "C04",
            OvertakeEvaluationInput(
                "C04", "Kintetsu-Nagoya", TrainServiceClass.LOCAL, TrainServiceClass.EXPRESS,
                84, 8_200, 510, 330, 58, 90,
                360, 120, 45, 30, 30,
                false, 0, false, 0, 0,
                StationRefugeProfile("JP-KINTETSU-KANIE", "蟹江", 4, 2, 0, 2, 0, 180, true, false),
                null,
            ),
            "status=okPassThroughRefuge|action=passThroughRefuge|hold=420|margin=30|flags=none",
        ),
        AuditCase(
            "C05",
            OvertakeEvaluationInput(
                "C05", "Kintetsu-Nagoya", TrainServiceClass.LOCAL, TrainServiceClass.EXPRESS,
                84, 8_200, 510, 330, 58, 90,
                375, 120, 45, 30, 30,
                false, 0, false, 0, 0,
                StationRefugeProfile("JP-KINTETSU-KANIE", "蟹江", 4, 2, 0, 2, 0, 180, true, false),
                null,
            ),
            "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=45|flags=none",
        ),
        AuditCase(
            "C06",
            OvertakeEvaluationInput(
                "C06", "TRA-North-ThreeTrack", TrainServiceClass.LOCAL, TrainServiceClass.LIMITED_EXPRESS,
                200, 6_400, 390, 210, 60, 110,
                240, 150, 45, 30, 40,
                false, 0, false, 4, 1_200,
                StationRefugeProfile("TW-TRA-XIZHI", "汐止", 3, 2, 0, 1, 0, 260, false, false),
                null,
            ),
            "status=okPassThroughRefuge|action=passThroughRefuge|hold=300|margin=-120|flags=none",
        ),
        AuditCase(
            "C07",
            OvertakeEvaluationInput(
                "C07", "TRA-Western-Trunk", TrainServiceClass.LOCAL, TrainServiceClass.LIMITED_EXPRESS,
                200, 9_000, 540, 330, 60, 98,
                50, 150, 45, 30, 40,
                true, 20, true, 0, 0,
                StationRefugeProfile("TW-TRA-SHULIN", "樹林", 4, 2, 0, 2, 0, 320, true, false),
                null,
            ),
            "status=okTimedTransferRefuge|action=timedTransferRefuge|hold=140|margin=-320|flags=crossPlatformTransferGuaranteed",
        ),
        AuditCase(
            "C08",
            OvertakeEvaluationInput(
                "C08", "TRA-North-Link", TrainServiceClass.FREIGHT_HEAVY, TrainServiceClass.LIMITED_EXPRESS,
                380, 11_000, 720, 420, 55, 95,
                360, 150, 45, 30, 0,
                false, 0, false, 8, 1_500,
                StationRefugeProfile("TW-TRA-CHONGDE", "崇德", 3, 2, 0, 1, 0, 260, false, false),
                StationRefugeProfile("TW-TRA-HEPING", "和平", 4, 2, 0, 2, 0, 460, false, false),
            ),
            "status=okSkipShortSidingToNext|action=skipToNextLongSiding|hold=0|margin=-120|flags=sidingLengthExceeded,skipShortSidingToFarStation,expressCautionedBehindFreight",
        ),
        AuditCase(
            "C09",
            OvertakeEvaluationInput(
                "C09", "TRA-North-Link", TrainServiceClass.FREIGHT_HEAVY, TrainServiceClass.LIMITED_EXPRESS,
                420, 10_000, 660, 380, 55, 95,
                240, 150, 45, 30, 0,
                false, 0, false, 5, 1_000,
                StationRefugeProfile("TW-TRA-XINBO", "新城短側線", 3, 2, 0, 1, 0, 280, false, false),
                StationRefugeProfile("TW-TRA-JINGMEI", "景美側線", 3, 2, 0, 1, 0, 360, false, false),
            ),
            "status=rejectedAllSidingsExceededLength|action=holdAtUpstreamStation|hold=300|margin=-220|flags=sidingLengthExceeded",
        ),
        AuditCase(
            "C10",
            OvertakeEvaluationInput(
                "C10", "TRA-Mountain-Line", TrainServiceClass.FREIGHT_HEAVY, TrainServiceClass.LIMITED_EXPRESS,
                340, 8_000, 540, 340, 54, 85,
                398, 150, 45, 30, 0,
                false, 0, false, 18, 4_200,
                StationRefugeProfile("TW-TRA-MIAOLI", "苗栗", 4, 2, 0, 2, 0, 420, false, false),
                null,
            ),
            "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=18|flags=heavyFreightClimbPriorityApplied",
        ),
        AuditCase(
            "C11",
            OvertakeEvaluationInput(
                "C11", "TRA-Mountain-Line", TrainServiceClass.LOCAL, TrainServiceClass.LIMITED_EXPRESS,
                160, 8_000, 540, 340, 54, 85,
                398, 150, 45, 30, 0,
                false, 0, false, 18, 4_200,
                StationRefugeProfile("TW-TRA-MIAOLI", "苗栗", 4, 2, 0, 2, 0, 420, false, false),
                null,
            ),
            "status=okPassThroughRefuge|action=passThroughRefuge|hold=458|margin=18|flags=none",
        ),
        AuditCase(
            "C12",
            OvertakeEvaluationInput(
                "C12", "Hankyu-Kyoto", TrainServiceClass.LOCAL, TrainServiceClass.LIMITED_EXPRESS,
                160, 7_000, 450, 270, 56, 94,
                180, 120, 45, 30, 30,
                false, 0, false, 0, 0,
                StationRefugeProfile("JP-HANKYU-SOJIJI-POCKET", "袋狀待避站", 4, 2, 0, 2, 2, 220, false, true),
                null,
            ),
            "status=okUpstreamHoldDeadlockGuard|action=holdAtUpstreamStation|hold=240|margin=-150|flags=sidingFullLockout,pocketSidingBlocked",
        ),
        AuditCase(
            "C13",
            OvertakeEvaluationInput(
                "C13", "TRA-Western-Trunk", TrainServiceClass.LOCAL, TrainServiceClass.LIMITED_EXPRESS,
                200, 7_200, 440, 260, 59, 100,
                90, 150, 45, 30, 35,
                true, 30, true, 0, 0,
                StationRefugeProfile("TW-TRA-YANGMEI", "楊梅", 3, 2, 0, 1, 0, 260, false, false),
                null,
            ),
            "status=degradedTransferBrokenToPassRefuge|action=passThroughRefuge|hold=180|margin=-240|flags=timedTransferBroken",
        ),
        AuditCase(
            "C14",
            OvertakeEvaluationInput(
                "C14", "JP-Kanto-Trunk", TrainServiceClass.LOCAL, TrainServiceClass.EXPRESS,
                160, 6_000, 360, 240, 60, 90,
                120, 120, 45, 30, 30,
                false, 0, false, 0, 0,
                StationRefugeProfile("JP-KANTO-CONGESTED", "正線佔滿樞紐", 4, 2, 2, 2, 1, 260, true, false),
                null,
            ),
            "status=rejectedNoEmergencyMainTrack|action=holdAtUpstreamStation|hold=0|margin=-150|flags=emergencyMainTrackViolated",
        ),
        AuditCase(
            "C15",
            OvertakeEvaluationInput(
                "C15", "TRA-Western-Derived", TrainServiceClass.LOCAL, TrainServiceClass.RAPID,
                160, 5_500, 0, 0, 64, 95,
                310, 120, 45, 30, 30,
                false, 0, false, 0, 0,
                StationRefugeProfile("TW-TRA-TAOYUAN", "桃園", 4, 2, 0, 2, 0, 260, true, false),
                null,
            ),
            "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=59|flags=none",
        ),
        AuditCase(
            "C16",
            OvertakeEvaluationInput(
                "C16", "Validation-Guard", TrainServiceClass.LOCAL, TrainServiceClass.EXPRESS,
                160, -500, 300, 200, 60, 90,
                180, 120, 45, 30, 30,
                false, 0, false, 0, 0,
                StationRefugeProfile("TW-TRA-TAOYUAN", "桃園", 4, 2, 0, 2, 0, 260, true, false),
                null,
            ),
            "status=rejectedInvalidInput|action=rejectInput|hold=0|margin=0|flags=invalidDistance",
        ),
    )

    // MARK: - The engine (decision 1545)

    @Test
    fun everyAuditCaseGivesItsPinnedSummary() {
        assertEquals(16, auditCases.size)
        assertEquals(16, auditCases.map { it.id }.toSet().size)
        for (case in auditCases) {
            assertEquals(case.id, case.expected, OvertakeLoopPriorityEngine.canonicalSummary(OvertakeLoopPriorityEngine.evaluate(case.input)))
        }
    }

    @Test
    fun theAuditDigestMatchesIosAndPython() {
        val joined = auditCases.joinToString("\n") { case ->
            "${case.id}:" + OvertakeLoopPriorityEngine.canonicalSummary(OvertakeLoopPriorityEngine.evaluate(case.input))
        }
        assertEquals("8c7a68228f6825a9", OvertakeLoopPriorityEngine.fnv1a64Hex(joined))
        assertEquals("cbf29ce484222325", OvertakeLoopPriorityEngine.fnv1a64Hex(""))
    }

    @Test
    fun runTimeRoundsUpAndOccupancyIsWholePermille() {
        assertEquals(310, OvertakeLoopPriorityEngine.derivedRunTimeSec(5_500, 64))
        assertEquals(209, OvertakeLoopPriorityEngine.derivedRunTimeSec(5_500, 95))
        val station = StationRefugeProfile("s", "S", 5, 2, 0, 3, 1, 300, false, false)
        assertEquals(333, OvertakeLoopPriorityEngine.sidingOccupancyPermille(station))
        assertEquals(1_000, OvertakeLoopPriorityEngine.sidingOccupancyPermille(station.copy(totalTracks = 2, sidingTracks = 0, occupiedSidingTracks = 0, sidingEffectiveLengthM = 0)))
        assertTrue(OvertakeLoopPriorityEngine.canStationAcceptSidingRefuge(station, 300))
        assertFalse(OvertakeLoopPriorityEngine.canStationAcceptSidingRefuge(station, 301))
        assertFalse(OvertakeLoopPriorityEngine.isValidStationTopology(station.copy(totalTracks = 4)))
    }

    // MARK: - Pairing along the corridor (Android)

    private val stops = listOf(
        OvertakeCorridorStop("A", 0, 0f, 0f),
        OvertakeCorridorStop("B", 1, 2_000f, 0f),
        OvertakeCorridorStop("C", 2, 6_000f, 0f),
    )

    private fun train(
        id: Long,
        line: Int,
        tier: TrainServiceClass,
        x: Float,
        yaw: Float = 0f,
        moving: Boolean = true,
        length: Int = 80,
        z: Float = 0f,
        highSpeed: Boolean = false,
    ) = OvertakeCorridorTrain(
        trainId = id, name = if (line == 0) "Harbour" else "Coast", lineIndex = line, tier = tier,
        speedKmh = OvertakeLoopPriorityAdvisor.speedKmh(tier, highSpeed), lengthMetres = length,
        x = x, z = z, yawRadians = yaw, moving = moving, callsAtCorridorStops = line == 0,
    )

    private val local = train(1, 0, TrainServiceClass.LOCAL, 1_500f)
    private val express = train(2, 1, TrainServiceClass.LIMITED_EXPRESS, 0f)

    @Test
    fun tiersAndSpeedsFromTheLine() {
        assertEquals(TrainServiceClass.FREIGHT_LIGHT, OvertakeLoopPriorityAdvisor.tierOf(true, false, "Coal", "F"))
        assertEquals(TrainServiceClass.LIMITED_EXPRESS, OvertakeLoopPriorityAdvisor.tierOf(false, true, "THSR", "HSR"))
        assertEquals(TrainServiceClass.LIMITED_EXPRESS, OvertakeLoopPriorityAdvisor.tierOf(false, false, "自強號", "TC"))
        assertEquals(TrainServiceClass.RAPID, OvertakeLoopPriorityAdvisor.tierOf(false, false, "區間快車", "R"))
        assertEquals(TrainServiceClass.EXPRESS, OvertakeLoopPriorityAdvisor.tierOf(false, false, "Airport Express", "A"))
        assertEquals(TrainServiceClass.LOCAL, OvertakeLoopPriorityAdvisor.tierOf(false, false, "Harbour", "H"))
        assertEquals(45, OvertakeLoopPriorityAdvisor.speedKmh(TrainServiceClass.LOCAL, false))
        assertEquals(90, OvertakeLoopPriorityAdvisor.speedKmh(TrainServiceClass.LIMITED_EXPRESS, false))
        assertEquals(200, OvertakeLoopPriorityAdvisor.speedKmh(TrainServiceClass.LIMITED_EXPRESS, true))
    }

    @Test
    fun aFasterTrainClosingOnALocalWithNoSidingHoldsItUpstream() {
        val report = OvertakeLoopPriorityAdvisor.report(0, stops, listOf(local, express), 8 * 3_600L, en)
        assertNotNull(report)
        report!!
        // Local: 500 m at 45 km/h = 40 s, dwell 30 s; express: 2,000 m at 90 km/h = 80 s, so a lead of 10 s.
        // B → C, 4,000 m: 320 s against 160 s; 10 - 160 - 120 - 30 = -300.
        assertEquals(-300, report.decision.expressClearMarginSec)
        assertEquals(OvertakeAction.HOLD_AT_UPSTREAM_STATION, report.decision.selectedAction)
        assertEquals(OvertakeStatusCode.OK_UPSTREAM_HOLD_DEADLOCK_GUARD, report.decision.statusCode)
        assertEquals(70, report.decision.slowExtraHoldSec)
        assertTrue(OvertakeDecisionFlag.NO_SIDING_AVAILABLE in report.decision.flags)
        assertEquals("08:01 · B → C", report.corridor)
        assertEquals("Harbour (Local) followed by Coast (Limited express)", report.trains)
        assertEquals("Hold at the previous station", report.recommendation)
        assertEquals("Run-ahead margin -300 s · Extra wait 70 s", report.timing)
        assertEquals("No siding at this station.", report.warning)
        assertEquals("No cross-platform connection for this pair.", report.transfer)
        assertEquals("Estimates · Train 80 m · Siding 0 m · Free main tracks 2", report.clearance)
        assertTrue(report.layoutAssumed)
    }

    @Test
    fun aKnownFourTrackStationLetsTheLocalWaitInTheLoop() {
        val four = stops.mapIndexed { i, stop -> if (i == 1) stop.copy(platformCount = 4) else stop }
        val report = OvertakeLoopPriorityAdvisor.report(0, four, listOf(local, express), 0, zh)!!
        assertEquals(OvertakeAction.PASS_THROUGH_REFUGE, report.decision.selectedAction)
        assertEquals(70, report.decision.slowExtraHoldSec)
        // The other line's express does not call here: no timed connection.
        assertEquals(OvertakeStatusCode.DEGRADED_TRANSFER_BROKEN_TO_PASS_REFUGE, report.connection?.statusCode)
        assertEquals("在本站待避，讓快車先行", report.recommendation)
        assertEquals("這兩班車無法在同一月台對側接續。", report.transfer)
        assertNull(report.warning)
        assertFalse(report.layoutAssumed)
        assertEquals("估算 · 車長 80 公尺 · 副線有效長 260 公尺 · 空正線 2 股", report.clearance)
    }

    @Test
    fun theShownExpressLineCallsSoATimedConnectionIsOffered() {
        val four = stops.mapIndexed { i, stop -> if (i == 1) stop.copy(platformCount = 4) else stop }
        val ownExpress = train(2, 0, TrainServiceClass.LIMITED_EXPRESS, 0f)
        val otherLocal = train(1, 1, TrainServiceClass.LOCAL, 1_500f)
        val report = OvertakeLoopPriorityAdvisor.report(0, four, listOf(otherLocal, ownExpress), 0, ja)!!
        // Lead 10 s plus the express's own 30 s dwell: 40 - 160 - 150 = -270.
        assertEquals(-270, report.decision.expressClearMarginSec)
        assertEquals(OvertakeAction.PASS_THROUGH_REFUGE, report.decision.selectedAction)
        assertEquals(100, report.decision.slowExtraHoldSec)
        assertEquals(OvertakeAction.TIMED_TRANSFER_REFUGE, report.connection?.selectedAction)
        assertEquals(100, report.connection?.slowExtraHoldSec)
        assertEquals("先行列車があと100秒待てば、同じホームの向かい側で接続できます。", report.transfer)
        assertEquals("この駅で後続の速い列車を待避", report.recommendation)
        assertEquals("先行余裕 -270秒・追加待ち時間 100秒", report.timing)
        assertEquals("待避線での緩急接続と先行余裕", report.title)
    }

    @Test
    fun aFarEnoughLeadRunsAhead() {
        val stopsBack = listOf(OvertakeCorridorStop("Z", 9, -30_000f, 0f)) + stops
        // The express 28 km back: 1,120 s to A, past the 600 s hold window.
        assertNull(OvertakeLoopPriorityAdvisor.report(0, stopsBack, listOf(local.copy(x = 0f), express.copy(x = -28_000f)), 0, en))
        // A local just leaving A with the express 7.7 km behind: a lead of 308 - 30 = 278 s,
        // 278 - 80 - 120 - 30 = +48 s, past the 45 s margin: it runs ahead to B.
        val early = local.copy(x = 0f)
        val behind = express.copy(x = -7_700f)
        val report = OvertakeLoopPriorityAdvisor.report(0, stopsBack, listOf(early, behind), 0, en)!!
        assertEquals("A", report.corridor.substringAfter("· ").substringBefore(" →"))
        assertEquals(48, report.decision.expressClearMarginSec)
        assertEquals(OvertakeAction.ESCAPE_TO_NEXT_REFUGE, report.decision.selectedAction)
        assertEquals("Run ahead to B", report.recommendation)
    }

    @Test
    fun noPairWithoutADifferenceAheadOrInTheSameDirection() {
        assertNull(OvertakeLoopPriorityAdvisor.report(0, stops, emptyList(), 0, en))
        assertNull(OvertakeLoopPriorityAdvisor.report(0, stops.take(1), listOf(local, express), 0, en))
        // Same tier and speed.
        assertNull(OvertakeLoopPriorityAdvisor.report(0, stops, listOf(local, local.copy(trainId = 3, x = 0f)), 0, en))
        // Opposite directions.
        assertNull(OvertakeLoopPriorityAdvisor.report(0, stops, listOf(local, express.copy(yawRadians = Math.PI.toFloat())), 0, en))
        // The faster train is ahead.
        assertNull(OvertakeLoopPriorityAdvisor.report(0, stops, listOf(local, express.copy(x = 1_800f)), 0, en))
        // A freight train never overtakes.
        assertNull(OvertakeLoopPriorityAdvisor.report(0, stops, listOf(local, express.copy(tier = TrainServiceClass.FREIGHT_LIGHT)), 0, en))
        // Another line's train off the corridor does not share it.
        assertNull(OvertakeLoopPriorityAdvisor.report(0, stops, listOf(local, express.copy(z = 200f)), 0, en))
        // Only other lines' trains: not this line's diagram.
        assertNull(OvertakeLoopPriorityAdvisor.report(0, stops, listOf(local.copy(lineIndex = 2), express), 0, en))
    }

    @Test
    fun aTrainStandingAtTheStationTakesItsOnlySiding() {
        val three = stops.mapIndexed { i, stop -> if (i == 1) stop.copy(platformCount = 3) else stop }
        val parked = train(9, 3, TrainServiceClass.LOCAL, 2_000f, moving = false)
        val report = OvertakeLoopPriorityAdvisor.report(0, three, listOf(local, express, parked), 0, en)!!
        assertEquals("All sidings are occupied.", report.warning)
        assertEquals(OvertakeAction.HOLD_AT_UPSTREAM_STATION, report.decision.selectedAction)
        assertTrue(OvertakeDecisionFlag.SIDING_FULL_LOCKOUT in report.decision.flags)
    }

    @Test
    fun aTrainLongerThanTheSidingIsWarned() {
        val four = stops.mapIndexed { i, stop -> if (i == 1) stop.copy(platformCount = 4) else stop }
        val report = OvertakeLoopPriorityAdvisor.report(0, four, listOf(local.copy(lengthMetres = 300), express), 0, en)!!
        assertEquals("The train is too long for the siding.", report.warning)
        assertTrue(OvertakeDecisionFlag.SIDING_LENGTH_EXCEEDED in report.decision.flags)
    }

    @Test
    fun everyLanguageFillsEveryLine() {
        val titles = HashSet<String>()
        for (language in AdvisorLanguage.entries) {
            val report = OvertakeLoopPriorityAdvisor.report(0, stops, listOf(local, express), 0, language)!!
            titles.add(report.title)
            for (text in listOf(report.title, report.corridor, report.trains, report.recommendation, report.timing,
                report.transfer!!, report.clearance, report.warning!!)) {
                assertTrue(text.isNotEmpty() && !text.contains("{0}"))
            }
            assertTrue(report.timing.contains("-300"))
        }
        assertEquals(3, titles.size)
        val source = StringsAndWiringTestSources.source("OvertakeLoopPriorityAdvisor.kt")
        for (term in listOf("折返し", "閉そく", "区間閉鎖")) assertFalse(term, source.contains(term))
    }
}

package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.TimetableAnomalySeverity as S
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/**
 * Decision 1720: the train diagram's service diagnostics, as iOS
 * `TrainDiagramAnomalyAdvisorTests` and the anomaly and refund cases of
 * `TimetableAnomalyRerouteSpec` pin them (decisions 1521, 1620).
 */
class TrainDiagramAnomalyAdvisorTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE

    private fun sample(
        id: Long,
        due: Long = 1_000,
        late: Long = 0,
        left: Long? = null,
        arrived: Long? = null,
        held: Boolean = false,
        express: Boolean = false,
    ) = DiagramAnomalySample(AnomalyDiagramRunning(id, "T$id", late), due, left, arrived, held, express)

    private fun trip(
        id: Long,
        due: Long = 1_000,
        reverse: Boolean = false,
        dwell: Long? = null,
        service: Int = 0,
        empty: Boolean = false,
    ): AnomalyDiagramTrip {
        val start = if (reverse) 2.0 else 0.0
        val end = if (reverse) 0.0 else 2.0
        val points = mutableListOf(AnomalyDiagramPoint(due - 600, start), AnomalyDiagramPoint(due, end))
        if (dwell != null) {
            points.add(AnomalyDiagramPoint(due + dwell, end))
            points.add(AnomalyDiagramPoint(due + dwell + 600, start))
        }
        return AnomalyDiagramTrip("$id-$due", id, "T$id", service, empty, listOf(points))
    }

    private fun report(
        samples: List<DiagramAnomalySample>,
        trips: List<AnomalyDiagramTrip> = emptyList(),
        ring: Boolean = false,
        region: AdvisorRailRegion? = null,
        language: AdvisorLanguage = en,
    ) = TrainDiagramAnomalyAdvisor.report(samples, trips, lastRow = 2, isRing = ring, region = region, language = language)

    // MARK: The engine's pinned cases (decision 1521)

    @Test
    fun anomalyCasesMatchTheirPinnedLines() {
        val O = TimetableAnomalyObservation
        val cases = listOf(
            "C01" to listOf(O.bunching("jr-yamanote-outer-0812", 238, 95)),
            "C02" to listOf(O.bunching("jr-yamanote-outer-0816", 240, 96)),
            "C03" to listOf(O.stall("tra-taitung-guanshan-chishang-0631", 360, false)),
            "C14" to listOf(O.turnaround("trtc-r-xiangshan-0812", 29_550, 150, 29_640)),
            "C15" to listOf(O.transfer("mtr-tsing-yi-tcl-ael-0820", 30_300, 60, 30_030, 20)),
            "C16" to listOf(
                O.stall("vr-commuter-p-0745", 600, false),
                O.bunching("vr-commuter-p-0752", 600, 180),
                O.transfer("vr-pasila-p-to-ic-0738", 27_400, 240, 27_300, 60),
                O.stall("vr-commuter-i-0748-platform", 900, true),
            ),
        )
        val expected = listOf(
            "C01 anomaly severity=advisory count=1 maxImpact=143s [headwayBunching jr-yamanote-outer-0812 headway=399‰ impact=143s]",
            "C02 anomaly severity=normal count=0 maxImpact=0s []",
            "C03 anomaly severity=warning count=1 maxImpact=360s [prolongedSectionStall tra-taitung-guanshan-chishang-0631 impact=360s lead=240s]",
            "C14 anomaly severity=advisory count=1 maxImpact=60s [terminalTurnaroundShortfall trtc-r-xiangshan-0812 impact=60s]",
            "C15 anomaly severity=warning count=1 maxImpact=310s [missedTransferCascade mtr-tsing-yi-tcl-ael-0820 impact=310s]",
            "C16 anomaly severity=critical count=3 maxImpact=600s [prolongedSectionStall vr-commuter-p-0745 impact=600s lead=0s; headwayBunching vr-commuter-p-0752 headway=300‰ impact=420s; missedTransferCascade vr-pasila-p-to-ic-0738 impact=280s]",
        )
        assertEquals(expected, cases.map { (id, observations) -> TimetableAnomalyEngine.formatAnomalies(id, observations) })
    }

    @Test
    fun refundCasesMatchTheirPinnedLines() {
        val cases = listOf(
            "C05" to TimetableDelayIncident(TimetableDelayRegion.TAIWAN, TimetableDelayServiceCategory.TAIWAN_INTERCITY, 30, 1_495, 0),
            "C06" to TimetableDelayIncident(TimetableDelayRegion.TAIWAN, TimetableDelayServiceCategory.TAIWAN_INTERCITY, 60, 1_495, 0),
            "C07" to TimetableDelayIncident(TimetableDelayRegion.JAPAN, TimetableDelayServiceCategory.JAPAN_EXPRESS, 119, 14_720, 5_810),
            "C08" to TimetableDelayIncident(TimetableDelayRegion.JAPAN, TimetableDelayServiceCategory.JAPAN_EXPRESS, 120, 14_720, 5_810),
            "C09" to TimetableDelayIncident(TimetableDelayRegion.HONG_KONG, TimetableDelayServiceCategory.URBAN_METRO, 20, 1_260, 0),
            "C10" to TimetableDelayIncident(TimetableDelayRegion.FINLAND, TimetableDelayServiceCategory.FINLAND_RAIL, 60, 8_390, 0),
            "C11" to TimetableDelayIncident(TimetableDelayRegion.FINLAND, TimetableDelayServiceCategory.FINLAND_RAIL, 120, 8_390, 0),
        )
        val expected = listOf(
            "C05 refund region=taiwan category=taiwanIntercity delay=30min tier=500‰ base=wholeFare amount=747 TWD certificate=no reputation=-9",
            "C06 refund region=taiwan category=taiwanIntercity delay=60min tier=1000‰ base=wholeFare amount=1495 TWD certificate=no reputation=-18",
            "C07 refund region=japan category=japanExpress delay=119min tier=0‰ base=none amount=0 JPY certificate=no reputation=-11",
            "C08 refund region=japan category=japanExpress delay=120min tier=1000‰ base=expressSurcharge amount=5810 JPY certificate=no reputation=-20",
            "C09 refund region=hongKong category=urbanMetro delay=20min tier=0‰ base=none amount=0 HKD-cent certificate=yes reputation=-15",
            "C10 refund region=finland category=finlandRail delay=60min tier=250‰ base=wholeFare amount=2097 EUR-cent certificate=no reputation=-8",
            "C11 refund region=finland category=finlandRail delay=120min tier=500‰ base=wholeFare amount=4195 EUR-cent certificate=no reputation=-16",
        )
        assertEquals(expected, cases.map { (id, incident) -> TimetableAnomalyEngine.formatRefund(id, incident) })
    }

    @Test
    fun theEngineRefusesOutOfRangeAndMismatchedInputs() {
        try {
            TimetableAnomalyEngine.detect(TimetableAnomalyObservation.bunching("x", 600, -1))
            fail("negative headway accepted")
        } catch (error: TimetableAnomalyError.OutOfRange) {
            assertEquals("measuredHeadwaySec", error.field)
        }
        try {
            TimetableAnomalyEngine.detect(TimetableAnomalyObservation.stall("x", 1_000_000_001, false))
            fail("stall over the guard accepted")
        } catch (error: TimetableAnomalyError.OutOfRange) {
            assertEquals("stallSec", error.field)
        }
        try {
            TimetableAnomalyEngine.compensate(
                TimetableDelayIncident(TimetableDelayRegion.FINLAND, TimetableDelayServiceCategory.URBAN_METRO, 30, 0, 0),
            )
            fail("urban metro in Finland accepted")
        } catch (error: TimetableAnomalyError.RegionCategoryMismatch) {
            assertEquals(TimetableDelayRegion.FINLAND, error.region)
        }
        val overlapping = TimetableAnomalyRegistry.refundTiers + TimetableRefundTier(
            TimetableDelayServiceCategory.TAIWAN_INTERCITY, 45, null, 100, TimetableRefundBase.WHOLE_FARE, false, 0,
        )
        try {
            TimetableAnomalyEngine.refundTier(TimetableDelayServiceCategory.TAIWAN_INTERCITY, 50, overlapping)
            fail("overlapping tiers accepted")
        } catch (error: TimetableAnomalyError.OverlappingTiers) {
            assertEquals(50L, error.minute)
        }
        assertNull(TimetableAnomalyEngine.refundTier(TimetableDelayServiceCategory.TAIWAN_INTERCITY, 29))
        // The largest inputs stay exact in 64 bits.
        val big = TimetableAnomalyEngine.detect(TimetableAnomalyObservation.bunching("x", 1_000_000_000, 1))!!
        assertEquals(999_999_999L, big.impactSec)
        assertEquals(0L, big.headwayPermille)
    }

    @Test
    fun severityLadder() {
        fun hit(kind: TimetableAnomalyKind, impact: Long) = TimetableAnomalyEngine.DetectedAnomaly(kind, "x", impact, null, null)
        val bunch = TimetableAnomalyKind.HEADWAY_BUNCHING
        val stall = TimetableAnomalyKind.PROLONGED_SECTION_STALL
        assertEquals(S.NORMAL, TimetableAnomalyEngine.severity(emptyList()))
        assertEquals(S.ADVISORY, TimetableAnomalyEngine.severity(listOf(hit(bunch, 299))))
        assertEquals(S.WARNING, TimetableAnomalyEngine.severity(listOf(hit(bunch, 300))))
        assertEquals(S.WARNING, TimetableAnomalyEngine.severity(listOf(hit(bunch, 1), hit(bunch, 1))))
        assertEquals(S.WARNING, TimetableAnomalyEngine.severity(listOf(hit(stall, 360))))
        assertEquals(S.CRITICAL, TimetableAnomalyEngine.severity(listOf(hit(stall, 600))))
        assertEquals(S.CRITICAL, TimetableAnomalyEngine.severity(listOf(hit(bunch, 900))))
        assertEquals(S.CRITICAL, TimetableAnomalyEngine.severity(listOf(hit(bunch, 1), hit(bunch, 1), hit(bunch, 1))))
    }

    // MARK: The advisor (iOS TrainDiagramAnomalyAdvisorTests)

    @Test
    fun normalAndInsufficientData() {
        val samples = listOf(sample(1), sample(2, due = 1_240))
        val plans = listOf(trip(1), trip(2, due = 1_240))
        for (result in listOf(
            report(emptyList(), plans), report(samples, plans), report(listOf(sample(1)), plans),
            report(samples), report(listOf(sample(1, late = 360)), listOf(trip(1))),
        )) {
            assertEquals(S.NORMAL, result.severity)
            assertTrue(result.anomalies.isEmpty())
            assertTrue(result.compensation.isEmpty())
        }
    }

    @Test
    fun measuredDepartureGapStrictlyBelowFortyPercent() {
        val plans = listOf(trip(1), trip(2, due = 1_240))
        fun pair(gap: Long) = listOf(sample(1, left = 550), sample(2, due = 1_240, left = 550 + gap))
        val result = report(pair(95), plans)
        val item = result.anomalies.first()
        assertEquals(S.ADVISORY, result.severity)
        assertEquals(TimetableAnomalyKind.HEADWAY_BUNCHING, item.kind)
        assertEquals(145L, item.impactSec)
        assertTrue(item.detail.contains("Departures"))
        assertEquals("headwayBunching-1-2", item.id)
        assertEquals("Advisory · T1 · T2", item.title)
        assertTrue(report(pair(96), plans).anomalies.isEmpty())
        assertTrue(
            report(listOf(sample(1, left = 550), sample(2, due = 1_179, left = 580)), listOf(trip(1), trip(2, due = 1_179)))
                .anomalies.isEmpty(),
        )
        for (other in listOf(
            trip(2, due = 1_240, reverse = true), trip(2, due = 1_240, service = 1),
            trip(2, due = 1_240, empty = true), trip(2, due = 1_200),
        )) {
            assertTrue(report(pair(95), listOf(trip(1), other)).anomalies.isEmpty())
        }
    }

    @Test
    fun liveProjectedGapsOnlyCompareNeighboursAndUseCurrentCycle() {
        val samples = listOf(sample(1, late = 360), sample(2, due = 1_240, late = 180), sample(3, due = 1_480))
        val result = report(samples, listOf(trip(1, due = 800), trip(3, due = 1_480), trip(2, due = 1_240), trip(1)))
        assertEquals(listOf(180L, 180L), result.anomalies.map { it.impactSec })
        assertEquals(listOf(S.ADVISORY, S.ADVISORY), result.anomalies.map { it.severity })
        assertEquals(S.WARNING, result.severity)
        assertEquals(2, result.anomalies.map { it.id }.toSet().size)
        assertTrue(result.anomalies.first().detail.contains("Arrivals estimated"))
    }

    @Test
    fun differentLegsCompareTheSameDestination() {
        val trailing = AnomalyDiagramTrip(
            "2", 2, "T2", 0, false,
            listOf(listOf(AnomalyDiagramPoint(640, 0.0), AnomalyDiagramPoint(940, 1.0), AnomalyDiagramPoint(1_240, 2.0))),
        )
        val leading = AnomalyDiagramTrip(
            "1", 1, "T1", 0, false,
            listOf(listOf(AnomalyDiagramPoint(700, 1.0), AnomalyDiagramPoint(1_000, 2.0))),
        )
        val trains = listOf(sample(1, late = 145, left = 845), sample(2, due = 940, left = 640))
        assertEquals(listOf(145L), report(trains, listOf(leading, trailing)).anomalies.map { it.impactSec })
    }

    @Test
    fun onlyHeldTrainsBetweenStopsRaiseStallWarnings() {
        assertEquals(S.NORMAL, report(listOf(sample(1, late = 359, held = true))).severity)
        assertEquals(S.NORMAL, report(listOf(sample(1, late = 600, arrived = 800, held = true))).severity)
        assertEquals(S.NORMAL, report(listOf(sample(1, late = 600))).severity)
        val warning = report(listOf(sample(1, late = 360, held = true)))
        assertEquals(S.WARNING, warning.severity)
        assertEquals(TimetableAnomalyKind.PROLONGED_SECTION_STALL, warning.anomalies.first().kind)
        assertEquals(360L, warning.anomalies.first().impactSec)
        assertEquals(S.CRITICAL, report(listOf(sample(1, late = 600, held = true))).severity)
    }

    @Test
    fun turnaroundUsesSameTrainAndActualArrivalWhenAvailable() {
        val due = 1_500_000_000L
        val plans = listOf(trip(1, due = due, dwell = 120))
        val margin = 120 - TimetableAnomalyConstants.TERMINAL_MINIMUM_SEC
        assertTrue(report(listOf(sample(1, due = due, late = margin)), plans).anomalies.isEmpty())
        val late = sample(1, due = due, late = margin + 1)
        val result = report(listOf(late), plans)
        assertEquals(TimetableAnomalyKind.TERMINAL_TURNAROUND_SHORTFALL, result.anomalies.first().kind)
        assertEquals(1L, result.anomalies.first().impactSec)
        assertEquals("終點站折返時間估計不足 1 秒", report(listOf(late), plans, language = zh).anomalies.first().detail)
        assertEquals("終着駅での折り返し時間が約1秒不足", report(listOf(late), plans, language = ja).anomalies.first().detail)
        val atTerminal = sample(1, due = due, arrived = due + margin + 10)
        assertEquals(10L, report(listOf(atTerminal), plans).anomalies.first().impactSec)
        val early = sample(1, due = due, arrived = due - 20)
        assertTrue(report(listOf(early), listOf(trip(1, due = due, dwell = 30))).anomalies.isEmpty())
        assertTrue(report(listOf(late), plans, ring = true).anomalies.isEmpty())
        assertTrue(report(listOf(late), listOf(trip(1, due = due), trip(2, due = due, dwell = 60))).anomalies.isEmpty())
    }

    @Test
    fun anOverflowingEstimateOrAFractionalRowIsSkipped() {
        val due = Long.MAX_VALUE - 10
        assertTrue(report(listOf(sample(1, due = due, late = 20)), listOf(trip(1, due = due))).anomalies.isEmpty())
        val fractional = AnomalyDiagramTrip(
            "1", 1, "T1", 0, false,
            listOf(listOf(AnomalyDiagramPoint(400, 0.5), AnomalyDiagramPoint(1_000, 2.0))),
        )
        assertTrue(report(listOf(sample(1, late = 7_200, held = false)), listOf(fractional)).anomalies.isEmpty())
    }

    @Test
    fun regionAndServiceMapping() {
        val A = TrainDiagramAnomalyAdvisor
        assertEquals(TimetableDelayRegion.TAIWAN, A.delayRegion(null))
        assertEquals(TimetableDelayRegion.TAIWAN, A.delayRegion(AdvisorRailRegion.TAIWAN))
        assertEquals(TimetableDelayRegion.JAPAN, A.delayRegion(AdvisorRailRegion.KYUSHU))
        assertEquals(TimetableDelayRegion.JAPAN, A.delayRegion(AdvisorRailRegion.KANSAI))
        assertEquals(TimetableDelayRegion.HONG_KONG, A.delayRegion(AdvisorRailRegion.HONG_KONG))
        assertEquals(TimetableDelayRegion.FINLAND, A.delayRegion(AdvisorRailRegion.ROVANIEMI))
        assertTrue(A.isExpress(null, highSpeedLine = true))
        assertFalse(A.isExpress(null, highSpeedLine = false))
        assertTrue(A.isExpress(AnomalyTrainTypeTraits(isHighSpeed = true, isRailwayFamily = true, fareClass = 0), false))
        assertTrue(A.isExpress(AnomalyTrainTypeTraits(isHighSpeed = false, isRailwayFamily = true, fareClass = 1_001), false))
        assertFalse(A.isExpress(AnomalyTrainTypeTraits(isHighSpeed = false, isRailwayFamily = true, fareClass = 1_000), false))
        assertFalse(A.isExpress(AnomalyTrainTypeTraits(isHighSpeed = false, isRailwayFamily = false, fareClass = 5_000), false))
        assertTrue(A.isExpress(AnomalyTrainTypeTraits(isHighSpeed = false, isRailwayFamily = false, fareClass = 0), true))
        assertEquals(TimetableDelayServiceCategory.URBAN_METRO, A.category(TimetableDelayRegion.JAPAN, false))
        assertEquals(TimetableDelayServiceCategory.URBAN_METRO, A.category(TimetableDelayRegion.TAIWAN, false))
        assertEquals(TimetableDelayServiceCategory.JAPAN_EXPRESS, A.category(TimetableDelayRegion.JAPAN, true))
        assertEquals(TimetableDelayServiceCategory.URBAN_METRO, A.category(TimetableDelayRegion.HONG_KONG, true))
        assertEquals(TimetableDelayServiceCategory.FINLAND_RAIL, A.category(TimetableDelayRegion.FINLAND, false))
    }

    @Test
    fun regionalTiersAndReputation() {
        data class Case(val region: AdvisorRailRegion?, val express: Boolean, val minutes: Long, val share: Long, val points: Long, val phrase: String)
        val cases = listOf(
            Case(null, true, 30, 50, 9, "fare"), Case(AdvisorRailRegion.TAIWAN, true, 60, 100, 18, "fare"),
            Case(AdvisorRailRegion.KANSAI, true, 120, 100, 20, "surcharge only"),
            Case(AdvisorRailRegion.HONG_KONG, true, 20, 0, 15, "certificate"),
            Case(AdvisorRailRegion.KYUSHU, false, 20, 0, 15, "certificate"),
            Case(AdvisorRailRegion.TAIWAN, false, 20, 0, 15, "certificate"),
            Case(AdvisorRailRegion.ROVANIEMI, false, 60, 25, 8, "fare"),
            Case(AdvisorRailRegion.ROVANIEMI, true, 120, 50, 16, "fare"),
        )
        for (c in cases) {
            val result = report(listOf(sample(1, late = c.minutes * 60, express = c.express)), region = c.region)
            val refund = result.compensation.first()
            assertEquals(c.share, refund.refundPercent)
            assertEquals(c.points, refund.penaltyPoints)
            assertTrue(refund.summary, refund.summary.contains(c.phrase))
            assertTrue(refund.summary.contains("−${c.points}"))
            assertTrue(result.badge.contains("Delay risk"))
            val earlier = report(listOf(sample(1, late = c.minutes * 60 - 1, express = c.express)), region = c.region)
            assertNotEquals(c.share, earlier.compensation.firstOrNull()?.refundPercent)
        }
        val mixed = listOf(sample(1, late = 1_800, express = true), sample(2, late = 1_800))
        assertEquals(listOf(50L, 0L), report(mixed, region = AdvisorRailRegion.TAIWAN).compensation.map { it.refundPercent })
        val freight = TrainDiagramAnomalyAdvisor.report(mixed, emptyList(), 2, freight = true, region = AdvisorRailRegion.TAIWAN, language = en)
        assertTrue(freight.compensation.isEmpty())
        assertNull(freight.compensationRules)
        assertEquals(
            "T1 · 30 min late (30 min threshold). 50% of the fare. Reputation −9",
            report(listOf(sample(1, late = 1_800, express = true)), region = AdvisorRailRegion.TAIWAN).compensation.single().summary,
        )
        assertEquals(
            "T1 · 誤點 30 分，達 30 分門檻。退票價 50%，聲譽 −9",
            report(listOf(sample(1, late = 1_800, express = true)), region = AdvisorRailRegion.TAIWAN, language = zh)
                .compensation.single().summary,
        )
    }

    @Test
    fun rulesAndThresholdsReadTheContract() {
        val taiwan = report(emptyList(), region = AdvisorRailRegion.TAIWAN)
        assertEquals("Intercity · 30+ min · 50% of the fare\nIntercity · 60+ min · 100% of the fare\nCommuter · 20+ min · Delay certificate only, no refund", taiwan.compensationRules)
        assertEquals("Taiwan · No compensation due", taiwan.compensationTitle)
        assertEquals("Normal", taiwan.badge)
        assertEquals("Service diagnostics", taiwan.title)
        assertEquals(
            "Bunching occurs below 40% of a scheduled gap of at least 180 s in the same direction.\n" +
                "A possible stop between stations triggers a warning at 360 s late and becomes critical at 600 s.\n" +
                "Allow at least 42 s to turn around.",
            taiwan.thresholds,
        )
        val finland = report(emptyList(), region = AdvisorRailRegion.ROVANIEMI, language = ja)
        assertEquals("鉄道 · 60分以上 · 運賃の25%を払い戻し\n鉄道 · 120分以上 · 運賃の50%を払い戻し", finland.compensationRules)
        assertEquals("フィンランド · 補償基準未満", finland.compensationTitle)
    }

    @Test
    fun allVisibleTextHasThreeLanguages() {
        fun strings(language: AdvisorLanguage, region: AdvisorRailRegion): List<String> {
            val samples = listOf(
                sample(1, late = 7_200, left = 600, held = true, express = true),
                sample(2, due = 1_240, late = 1_200, left = 650),
            )
            val result = report(samples, listOf(trip(1, dwell = 120), trip(2, due = 1_240)), region = region, language = language)
            assertEquals(3, result.anomalies.size)
            assertEquals(S.CRITICAL, result.severity)
            val normal = report(emptyList(), region = region, language = language)
            val risk = report(listOf(sample(1, late = 7_200)), region = region, language = language)
            val estimated = report(
                listOf(sample(1, late = 145), sample(2, due = 1_240)), listOf(trip(1), trip(2, due = 1_240)),
                region = region, language = language,
            )
            val values = mutableListOf(
                normal.badge, normal.compensationTitle, result.badge, result.title, result.thresholdsTitle,
                result.thresholds, result.compensationTitle, result.compensationRules ?: "",
                risk.badge, estimated.badge, estimated.anomalies.firstOrNull()?.detail ?: "",
            )
            values += result.anomalies.flatMap { listOf(it.title, it.detail) }
            values += result.compensation.map { it.summary }
            return values
        }
        for (region in AdvisorRailRegion.values()) {
            val english = strings(en, region)
            assertFalse(english.contains(""))
            for (language in listOf(zh, ja)) {
                val localized = strings(language, region)
                assertEquals(english.size, localized.size)
                for ((text, original) in localized.zip(english)) {
                    assertTrue(text.isNotEmpty())
                    assertNotEquals(original, text)
                }
            }
        }
    }

    @Test
    fun aSampleIsBuiltFromTheTrainAsIosBuildsIt() {
        val running = AnomalyDiagramRunning(7, "T7", 400)
        val A = TrainDiagramAnomalyAdvisor
        assertNull(A.sample(running, true, 1_000, 0, null, null, null, true, 5, false))
        assertNull(A.sample(running, false, null, 0, null, null, null, true, 5, false))
        val waiting = A.sample(running, false, 1_000, 2, 3_600, 500, 990, false, 0, true)!!
        assertEquals(1_000L + 2 * 3_600, waiting.scheduledArrival)
        assertEquals(990L, waiting.arrived)
        assertEquals(500L, waiting.lastDeparture)
        assertFalse(waiting.heldBetweenStops)
        assertTrue(waiting.express)
        assertTrue(A.sample(running, false, 1_000, 0, null, null, null, false, 5, false)!!.heldBetweenStops)
        assertTrue(A.sample(running, false, 1_000, 0, null, null, null, true, 0, false)!!.heldBetweenStops)
        val moving = A.sample(running, false, 1_000, 4, null, null, null, true, 5, false)!!
        assertFalse(moving.heldBetweenStops)
        assertEquals(1_000L, moving.scheduledArrival)
        assertEquals(6L, running.lateMinutes)
        assertTrue(running.isLate)
        assertFalse(AnomalyDiagramRunning(1, "", 59).isLate)
        assertEquals(1_440L, AnomalyDiagramRunning(1, "", Long.MAX_VALUE).lateMinutes)
    }
}

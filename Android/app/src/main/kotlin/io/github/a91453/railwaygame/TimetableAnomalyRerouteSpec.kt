package io.github.a91453.railwaygame

/**
 * Decision 2097 (Android 1:1 port of iOS decision 1521,
 * `Sources/GamePresentation/TimetableAnomalyRerouteSpec.swift`): completes the
 * timetable anomaly, detour ranking, and delay compensation contract by
 * reusing the anomaly and refund types already defined in
 * `TrainDiagramAnomalyAdvisor.kt` ([TimetableAnomalyConstants],
 * [TimetableAnomalyKind], [TimetableAnomalySeverity],
 * [TimetableAnomalyObservation], [TimetableDelayRegion],
 * [TimetableDelayServiceCategory], [TimetableRefundBase],
 * [TimetableRefundTier], [TimetableReputationRule], [TimetableDelayIncident],
 * [TimetableAnomalyRegistry]) and adding the reroute spec, contract metadata,
 * scenarios, and sixteen pinned verification cases.
 *
 * Data and checks only: whole numbers in `Long`, no GameCore or platform deps.
 */

/** Complete 17-constant set matching Swift `TimetableAnomalyRerouteConstants`. */
object TimetableAnomalyRerouteConstants {
    // Reused from TimetableAnomalyConstants (TrainDiagramAnomalyAdvisor.kt)
    const val BUNCHING_HEADWAY_PERMILLE = TimetableAnomalyConstants.BUNCHING_HEADWAY_PERMILLE
    const val BUNCHING_MINIMUM_SCHEDULED_HEADWAY_SEC = TimetableAnomalyConstants.BUNCHING_MINIMUM_SCHEDULED_HEADWAY_SEC
    const val STALL_WARNING_SEC = TimetableAnomalyConstants.STALL_WARNING_SEC
    const val DEADLOCK_RED_LINE_SEC = TimetableAnomalyConstants.DEADLOCK_RED_LINE_SEC
    const val WARNING_IMPACT_SEC = TimetableAnomalyConstants.WARNING_IMPACT_SEC
    const val CRITICAL_IMPACT_SEC = TimetableAnomalyConstants.CRITICAL_IMPACT_SEC
    val WARNING_ANOMALY_COUNT: Long = TimetableAnomalyConstants.WARNING_ANOMALY_COUNT.toLong()
    val CRITICAL_ANOMALY_COUNT: Long = TimetableAnomalyConstants.CRITICAL_ANOMALY_COUNT.toLong()
    const val MAX_PENALTY_PER_INCIDENT = TimetableAnomalyConstants.MAX_PENALTY_PER_INCIDENT
    const val PERMILLE_DENOMINATOR = TimetableAnomalyConstants.PERMILLE_DENOMINATOR
    const val MAXIMUM_INPUT_VALUE = TimetableAnomalyConstants.MAXIMUM_INPUT_VALUE

    // Reroute thresholds and weights
    /** A delay this long (or an interruption) asks for detour routes. */
    const val REROUTE_TRIGGER_DELAY_SEC = 600L

    /** Generalized minutes: each waiting minute counts this many times. */
    const val WAIT_MINUTE_WEIGHT = 2L

    /** Generalized minutes: each transfer adds this many minutes. */
    const val TRANSFER_PENALTY_MIN = 6L

    /** Generalized minutes: extra fare equal to 100% of original fare adds this many minutes, pro rata, rounded down. */
    const val FARE_EXCESS_PENALTY_MIN_PER_FULL_FARE = 30L

    /** A detour with more transfers than this is unviable. */
    const val MAX_TRANSFERS = 3L

    /** A detour whose wait plus ride exceeds this share of the original trip is unviable. */
    const val MAX_DURATION_PERMILLE = 2_500L
}

/** Whether a value is exact mathematics or a game default. */
enum class TimetableAnomalyValueStatus(val rawValue: String) {
    /** Follows from the definition (a unit, a formula's own arithmetic). */
    EXACT_MATH("exactMath"),

    /** Chosen for the game; not yet checked against the operators' terms. */
    GAME_DEFAULT("gameDefault"),
}

/** One row of the constants table. */
data class TimetableAnomalyContractConstant(
    val name: String,
    val value: Long,
    val unit: String,
    val status: TimetableAnomalyValueStatus,
    val note: String,
)

/** One exact formula of the contract, written as the engine computes it. */
data class TimetableAnomalyContractFormula(
    val id: String,
    val expression: String,
    val status: TimetableAnomalyValueStatus,
)

/** What kind of way round a candidate is. */
enum class TimetableDetourKind(val rawValue: String) {
    WAIT_ORIGINAL("waitOriginal"),
    PARALLEL_RAIL("parallelRail"),
    METRO_OR_PRIVATE("metroOrPrivate"),
    SHUTTLE_BUS("shuttleBus"),
}

/**
 * One candidate way to the destination. Route ids are lower-case ASCII
 * letters, digits and hyphens, so their order matches byte order in Swift and Python.
 */
data class TimetableDetourCandidate(
    val routeId: String,
    val kind: TimetableDetourKind,
    val inVehicleMin: Long,
    val waitMin: Long,
    val transferCount: Long,
    /** Fare on top of the original ticket, in the currency's smallest unit. */
    val extraFareMinor: Long,
)

/** The trip that went wrong and the candidates to rank. */
data class TimetableRerouteRequest(
    /** The original trip's timetabled ride, minutes (> 0). */
    val originalTripMin: Long,
    /** The original ticket, in the currency's smallest unit (> 0). */
    val originalFareMinor: Long,
    /** The delay expected on the original route. */
    val delaySec: Long,
    /** The original route is cut (no train runs through). */
    val isInterrupted: Boolean,
    val candidates: List<TimetableDetourCandidate>,
)

/** Contract metadata wrapping an existing [TimetableRefundTier]. */
data class TimetableRefundTierMetadata(
    val tier: TimetableRefundTier,
    val status: TimetableAnomalyValueStatus,
    val source: String,
)

/** Contract metadata wrapping an existing [TimetableReputationRule]. */
data class TimetableReputationRuleMetadata(
    val rule: TimetableReputationRule,
    val status: TimetableAnomalyValueStatus,
    val source: String,
)

/** One of the twelve regional dispatch and compensation scenarios. */
data class TimetableAnomalyScenario(
    val id: String,
    val region: TimetableDelayRegion,
    val title: String,
    val caseIds: List<String>,
)

/** What a pinned case computes. */
sealed class TimetableAnomalyCaseInput {
    data class Anomaly(val observations: List<TimetableAnomalyObservation>) : TimetableAnomalyCaseInput()
    data class Reroute(val request: TimetableRerouteRequest) : TimetableAnomalyCaseInput()
    data class Refund(val incident: TimetableDelayIncident) : TimetableAnomalyCaseInput()
}

/** One of the sixteen pinned verification cases and its exact output line. */
data class TimetableAnomalyVerificationCase(
    val id: String,
    val scenarioId: String,
    val input: TimetableAnomalyCaseInput,
    val expected: String,
)

/** Decision 1521's full registry (Android 1:1 port, decision 2097). */
object TimetableAnomalyRerouteRegistry {
    private val C = TimetableAnomalyRerouteConstants

    const val DECISION = 1521
    const val CONTRACT_ID = "TIMETABLE-ANOMALY-REROUTE-COMPENSATION-SPEC"

    val constants: List<TimetableAnomalyContractConstant> = listOf(
        TimetableAnomalyContractConstant("bunchingHeadwayPermille", C.BUNCHING_HEADWAY_PERMILLE, "permille", TimetableAnomalyValueStatus.GAME_DEFAULT, "measured < 400 permille of timetabled"),
        TimetableAnomalyContractConstant("bunchingMinimumScheduledHeadwaySec", C.BUNCHING_MINIMUM_SCHEDULED_HEADWAY_SEC, "s", TimetableAnomalyValueStatus.GAME_DEFAULT, "dense lines only"),
        TimetableAnomalyContractConstant("stallWarningSec", C.STALL_WARNING_SEC, "s", TimetableAnomalyValueStatus.GAME_DEFAULT, "early warning, 6 min"),
        TimetableAnomalyContractConstant("deadlockRedLineSec", C.DEADLOCK_RED_LINE_SEC, "s", TimetableAnomalyValueStatus.GAME_DEFAULT, "the contract's own 10 min red line"),
        TimetableAnomalyContractConstant("warningImpactSec", C.WARNING_IMPACT_SEC, "s", TimetableAnomalyValueStatus.GAME_DEFAULT, "severity ladder"),
        TimetableAnomalyContractConstant("criticalImpactSec", C.CRITICAL_IMPACT_SEC, "s", TimetableAnomalyValueStatus.GAME_DEFAULT, "severity ladder"),
        TimetableAnomalyContractConstant("warningAnomalyCount", C.WARNING_ANOMALY_COUNT, "count", TimetableAnomalyValueStatus.GAME_DEFAULT, "severity ladder"),
        TimetableAnomalyContractConstant("criticalAnomalyCount", C.CRITICAL_ANOMALY_COUNT, "count", TimetableAnomalyValueStatus.GAME_DEFAULT, "severity ladder"),
        TimetableAnomalyContractConstant("rerouteTriggerDelaySec", C.REROUTE_TRIGGER_DELAY_SEC, "s", TimetableAnomalyValueStatus.GAME_DEFAULT, "10 min or an interruption"),
        TimetableAnomalyContractConstant("waitMinuteWeight", C.WAIT_MINUTE_WEIGHT, "factor", TimetableAnomalyValueStatus.GAME_DEFAULT, "waiting counts double"),
        TimetableAnomalyContractConstant("transferPenaltyMin", C.TRANSFER_PENALTY_MIN, "min", TimetableAnomalyValueStatus.GAME_DEFAULT, "per transfer"),
        TimetableAnomalyContractConstant("fareExcessPenaltyMinPerFullFare", C.FARE_EXCESS_PENALTY_MIN_PER_FULL_FARE, "min", TimetableAnomalyValueStatus.GAME_DEFAULT, "per 100 percent extra fare, pro rata"),
        TimetableAnomalyContractConstant("maxTransfers", C.MAX_TRANSFERS, "count", TimetableAnomalyValueStatus.GAME_DEFAULT, "4 transfers are unviable"),
        TimetableAnomalyContractConstant("maxDurationPermille", C.MAX_DURATION_PERMILLE, "permille", TimetableAnomalyValueStatus.GAME_DEFAULT, "of the original trip"),
        TimetableAnomalyContractConstant("maxPenaltyPerIncident", C.MAX_PENALTY_PER_INCIDENT, "points", TimetableAnomalyValueStatus.GAME_DEFAULT, "reputation cap per late run"),
        TimetableAnomalyContractConstant("permilleDenominator", C.PERMILLE_DENOMINATOR, "permille", TimetableAnomalyValueStatus.EXACT_MATH, "one whole"),
        TimetableAnomalyContractConstant("maximumInputValue", C.MAXIMUM_INPUT_VALUE, "any", TimetableAnomalyValueStatus.EXACT_MATH, "overflow guard, not an operating threshold"),
    )

    val formulas: List<TimetableAnomalyContractFormula> = listOf(
        TimetableAnomalyContractFormula("headwayPermille", "measuredHeadwaySec * 1000 / scheduledHeadwaySec (floor)", TimetableAnomalyValueStatus.EXACT_MATH),
        TimetableAnomalyContractFormula("bunching", "scheduledHeadwaySec >= 180 && measuredHeadwaySec * 1000 < 400 * scheduledHeadwaySec", TimetableAnomalyValueStatus.EXACT_MATH),
        TimetableAnomalyContractFormula("turnaroundShortfall", "arrivalSec + minimumTurnaroundSec - nextDepartureSec > 0", TimetableAnomalyValueStatus.EXACT_MATH),
        TimetableAnomalyContractFormula("missedTransfer", "feederArrivalSec + minimumWalkSec - (connectingDepartureSec + maximumWaitGraceSec) > 0", TimetableAnomalyValueStatus.EXACT_MATH),
        TimetableAnomalyContractFormula("stallLead", "max(0, deadlockRedLineSec - stallSec)", TimetableAnomalyValueStatus.EXACT_MATH),
        TimetableAnomalyContractFormula("extraFarePenaltyMin", "extraFareMinor * 30 / originalFareMinor (floor)", TimetableAnomalyValueStatus.EXACT_MATH),
        TimetableAnomalyContractFormula("generalizedMinutes", "inVehicleMin + waitMin * 2 + transferCount * 6 + extraFarePenaltyMin", TimetableAnomalyValueStatus.EXACT_MATH),
        TimetableAnomalyContractFormula("durationUnviable", "(inVehicleMin + waitMin) * 1000 > originalTripMin * 2500", TimetableAnomalyValueStatus.EXACT_MATH),
        TimetableAnomalyContractFormula("ranking", "generalizedMinutes asc, transferCount asc, routeID asc", TimetableAnomalyValueStatus.EXACT_MATH),
        TimetableAnomalyContractFormula("refundAmount", "base * refundPermille / 1000 (floor to the smallest unit)", TimetableAnomalyValueStatus.EXACT_MATH),
        TimetableAnomalyContractFormula("reputation", "min(25, delayMin / minutesPerPoint + tier bonus)", TimetableAnomalyValueStatus.EXACT_MATH),
    )

    val refundTiers: List<TimetableRefundTier> = TimetableAnomalyRegistry.refundTiers

    val refundTierMetadata: List<TimetableRefundTierMetadata> = listOf(
        TimetableRefundTierMetadata(refundTiers[0], TimetableAnomalyValueStatus.GAME_DEFAULT, "game default after THSR and TRA reserved-train refund practice"),
        TimetableRefundTierMetadata(refundTiers[1], TimetableAnomalyValueStatus.GAME_DEFAULT, "game default after THSR and TRA reserved-train refund practice"),
        TimetableRefundTierMetadata(refundTiers[2], TimetableAnomalyValueStatus.GAME_DEFAULT, "game default after the JR express surcharge refund at two hours late"),
        TimetableRefundTierMetadata(refundTiers[3], TimetableAnomalyValueStatus.GAME_DEFAULT, "game default after urban delay certificates"),
        TimetableRefundTierMetadata(refundTiers[4], TimetableAnomalyValueStatus.GAME_DEFAULT, "EU Regulation 2021/782 Art. 19 principle, 25 percent"),
        TimetableRefundTierMetadata(refundTiers[5], TimetableAnomalyValueStatus.GAME_DEFAULT, "EU Regulation 2021/782 Art. 19 principle, 50 percent"),
    )

    val reputationRules: List<TimetableReputationRule> = TimetableAnomalyRegistry.reputationRules

    val reputationRuleMetadata: List<TimetableReputationRuleMetadata> = listOf(
        TimetableReputationRuleMetadata(reputationRules[0], TimetableAnomalyValueStatus.GAME_DEFAULT, "game default"),
        TimetableReputationRuleMetadata(reputationRules[1], TimetableAnomalyValueStatus.GAME_DEFAULT, "game default"),
        TimetableReputationRuleMetadata(reputationRules[2], TimetableAnomalyValueStatus.GAME_DEFAULT, "game default"),
        TimetableReputationRuleMetadata(reputationRules[3], TimetableAnomalyValueStatus.GAME_DEFAULT, "game default"),
    )

    val scenarios: List<TimetableAnomalyScenario> = listOf(
        TimetableAnomalyScenario("S01", TimetableDelayRegion.JAPAN, "Tokyo JR Yamanote outer loop bunching, 399 vs 400 permille", listOf("C01", "C02")),
        TimetableAnomalyScenario("S02", TimetableDelayRegion.TAIWAN, "TRA Taitung Line single-track stall, early warning at 360 s", listOf("C03")),
        TimetableAnomalyScenario("S03", TimetableDelayRegion.JAPAN, "Kansai JR Kobe Line suspended, Hankyu and Hanshin detours", listOf("C04")),
        TimetableAnomalyScenario("S04", TimetableDelayRegion.TAIWAN, "Taiwan High Speed Rail delay refund at 30 and 60 min", listOf("C05", "C06")),
        TimetableAnomalyScenario("S05", TimetableDelayRegion.JAPAN, "Shinkansen express surcharge refund at 119 vs 120 min", listOf("C07", "C08")),
        TimetableAnomalyScenario("S06", TimetableDelayRegion.HONG_KONG, "Hong Kong MTR 20 min delay certificate, no refund", listOf("C09")),
        TimetableAnomalyScenario("S07", TimetableDelayRegion.FINLAND, "Helsinki VR long-distance refund at 60 and 120 min", listOf("C10", "C11")),
        TimetableAnomalyScenario("S08", TimetableDelayRegion.JAPAN, "Tokyo JR Chuo Line suspended, 3 vs 4 transfers and 2500 permille", listOf("C12")),
        TimetableAnomalyScenario("S09", TimetableDelayRegion.TAIWAN, "TRA South-Link Line cut, no viable detour, hold", listOf("C13")),
        TimetableAnomalyScenario("S10", TimetableDelayRegion.TAIWAN, "Taipei Metro Xiangshan terminal turnaround shortfall", listOf("C14")),
        TimetableAnomalyScenario("S11", TimetableDelayRegion.HONG_KONG, "Hong Kong MTR Tsing Yi missed Airport Express transfer", listOf("C15")),
        TimetableAnomalyScenario("S12", TimetableDelayRegion.FINLAND, "Helsinki commuter ring stall, bunching and missed transfer", listOf("C16")),
    )

    val cases: List<TimetableAnomalyVerificationCase> = listOf(
        TimetableAnomalyVerificationCase(
            id = "C01",
            scenarioId = "S01",
            input = TimetableAnomalyCaseInput.Anomaly(
                listOf(
                    TimetableAnomalyObservation.bunching("jr-yamanote-outer-0812", 238L, 95L),
                ),
            ),
            expected = "C01 anomaly severity=advisory count=1 maxImpact=143s [headwayBunching jr-yamanote-outer-0812 headway=399‰ impact=143s]",
        ),
        TimetableAnomalyVerificationCase(
            id = "C02",
            scenarioId = "S01",
            input = TimetableAnomalyCaseInput.Anomaly(
                listOf(
                    TimetableAnomalyObservation.bunching("jr-yamanote-outer-0816", 240L, 96L),
                ),
            ),
            expected = "C02 anomaly severity=normal count=0 maxImpact=0s []",
        ),
        TimetableAnomalyVerificationCase(
            id = "C03",
            scenarioId = "S02",
            input = TimetableAnomalyCaseInput.Anomaly(
                listOf(
                    TimetableAnomalyObservation.stall("tra-taitung-guanshan-chishang-0631", 360L, false),
                ),
            ),
            expected = "C03 anomaly severity=warning count=1 maxImpact=360s [prolongedSectionStall tra-taitung-guanshan-chishang-0631 impact=360s lead=240s]",
        ),
        TimetableAnomalyVerificationCase(
            id = "C04",
            scenarioId = "S03",
            input = TimetableAnomalyCaseInput.Reroute(
                TimetableRerouteRequest(
                    originalTripMin = 21L,
                    originalFareMinor = 420L,
                    delaySec = 3_600L,
                    isInterrupted = true,
                    candidates = listOf(
                        TimetableDetourCandidate("jr-kobe-wait-original", TimetableDetourKind.WAIT_ORIGINAL, 21L, 60L, 0L, 0L),
                        TimetableDetourCandidate("hankyu-kobe-limited", TimetableDetourKind.METRO_OR_PRIVATE, 27L, 3L, 1L, 330L),
                        TimetableDetourCandidate("hanshin-main-limited", TimetableDetourKind.METRO_OR_PRIVATE, 31L, 4L, 1L, 330L),
                        TimetableDetourCandidate("kobe-shuttle-bus", TimetableDetourKind.SHUTTLE_BUS, 55L, 15L, 1L, 0L),
                    ),
                ),
            ),
            expected = "C04 reroute delay=3600s interrupted=yes decision=recommend route=hankyu-kobe-limited gen=62min transfers=1 ranked=[hankyu-kobe-limited:62, hanshin-main-limited:68] unviable=[jr-kobe-wait-original:duration, kobe-shuttle-bus:duration]",
        ),
        TimetableAnomalyVerificationCase(
            id = "C05",
            scenarioId = "S04",
            input = TimetableAnomalyCaseInput.Refund(
                TimetableDelayIncident(TimetableDelayRegion.TAIWAN, TimetableDelayServiceCategory.TAIWAN_INTERCITY, 30L, 1_495L, 0L),
            ),
            expected = "C05 refund region=taiwan category=taiwanIntercity delay=30min tier=500‰ base=wholeFare amount=747 TWD certificate=no reputation=-9",
        ),
        TimetableAnomalyVerificationCase(
            id = "C06",
            scenarioId = "S04",
            input = TimetableAnomalyCaseInput.Refund(
                TimetableDelayIncident(TimetableDelayRegion.TAIWAN, TimetableDelayServiceCategory.TAIWAN_INTERCITY, 60L, 1_495L, 0L),
            ),
            expected = "C06 refund region=taiwan category=taiwanIntercity delay=60min tier=1000‰ base=wholeFare amount=1495 TWD certificate=no reputation=-18",
        ),
        TimetableAnomalyVerificationCase(
            id = "C07",
            scenarioId = "S05",
            input = TimetableAnomalyCaseInput.Refund(
                TimetableDelayIncident(TimetableDelayRegion.JAPAN, TimetableDelayServiceCategory.JAPAN_EXPRESS, 119L, 14_720L, 5_810L),
            ),
            expected = "C07 refund region=japan category=japanExpress delay=119min tier=0‰ base=none amount=0 JPY certificate=no reputation=-11",
        ),
        TimetableAnomalyVerificationCase(
            id = "C08",
            scenarioId = "S05",
            input = TimetableAnomalyCaseInput.Refund(
                TimetableDelayIncident(TimetableDelayRegion.JAPAN, TimetableDelayServiceCategory.JAPAN_EXPRESS, 120L, 14_720L, 5_810L),
            ),
            expected = "C08 refund region=japan category=japanExpress delay=120min tier=1000‰ base=expressSurcharge amount=5810 JPY certificate=no reputation=-20",
        ),
        TimetableAnomalyVerificationCase(
            id = "C09",
            scenarioId = "S06",
            input = TimetableAnomalyCaseInput.Refund(
                TimetableDelayIncident(TimetableDelayRegion.HONG_KONG, TimetableDelayServiceCategory.URBAN_METRO, 20L, 1_260L, 0L),
            ),
            expected = "C09 refund region=hongKong category=urbanMetro delay=20min tier=0‰ base=none amount=0 HKD-cent certificate=yes reputation=-15",
        ),
        TimetableAnomalyVerificationCase(
            id = "C10",
            scenarioId = "S07",
            input = TimetableAnomalyCaseInput.Refund(
                TimetableDelayIncident(TimetableDelayRegion.FINLAND, TimetableDelayServiceCategory.FINLAND_RAIL, 60L, 8_390L, 0L),
            ),
            expected = "C10 refund region=finland category=finlandRail delay=60min tier=250‰ base=wholeFare amount=2097 EUR-cent certificate=no reputation=-8",
        ),
        TimetableAnomalyVerificationCase(
            id = "C11",
            scenarioId = "S07",
            input = TimetableAnomalyCaseInput.Refund(
                TimetableDelayIncident(TimetableDelayRegion.FINLAND, TimetableDelayServiceCategory.FINLAND_RAIL, 120L, 8_390L, 0L),
            ),
            expected = "C11 refund region=finland category=finlandRail delay=120min tier=500‰ base=wholeFare amount=4195 EUR-cent certificate=no reputation=-16",
        ),
        TimetableAnomalyVerificationCase(
            id = "C12",
            scenarioId = "S08",
            input = TimetableAnomalyCaseInput.Reroute(
                TimetableRerouteRequest(
                    originalTripMin = 28L,
                    originalFareMinor = 480L,
                    delaySec = 1_800L,
                    isInterrupted = true,
                    candidates = listOf(
                        TimetableDetourCandidate("jr-chuo-wait-original", TimetableDetourKind.WAIT_ORIGINAL, 28L, 45L, 0L, 0L),
                        TimetableDetourCandidate("keio-nambu-bubaigawara", TimetableDetourKind.METRO_OR_PRIVATE, 58L, 12L, 1L, 200L),
                        TimetableDetourCandidate("seibu-haijima-over-limit", TimetableDetourKind.METRO_OR_PRIVATE, 60L, 11L, 1L, 0L),
                        TimetableDetourCandidate("metro-seibu-monorail-three-transfers", TimetableDetourKind.METRO_OR_PRIVATE, 48L, 8L, 3L, 520L),
                        TimetableDetourCandidate("bus-hop-four-transfers", TimetableDetourKind.SHUTTLE_BUS, 40L, 5L, 4L, 300L),
                    ),
                ),
            ),
            expected = "C12 reroute delay=1800s interrupted=yes decision=recommend route=keio-nambu-bubaigawara gen=100min transfers=1 ranked=[keio-nambu-bubaigawara:100, metro-seibu-monorail-three-transfers:114] unviable=[jr-chuo-wait-original:duration, seibu-haijima-over-limit:duration, bus-hop-four-transfers:transfers]",
        ),
        TimetableAnomalyVerificationCase(
            id = "C13",
            scenarioId = "S09",
            input = TimetableAnomalyCaseInput.Reroute(
                TimetableRerouteRequest(
                    originalTripMin = 95L,
                    originalFareMinor = 364L,
                    delaySec = 7_200L,
                    isInterrupted = true,
                    candidates = listOf(
                        TimetableDetourCandidate("south-link-highway-bus", TimetableDetourKind.SHUTTLE_BUS, 150L, 90L, 2L, 0L),
                        TimetableDetourCandidate("north-link-detour-via-taipei", TimetableDetourKind.PARALLEL_RAIL, 420L, 30L, 2L, 1_000L),
                        TimetableDetourCandidate("south-link-wait-original", TimetableDetourKind.WAIT_ORIGINAL, 95L, 180L, 0L, 0L),
                    ),
                ),
            ),
            expected = "C13 reroute delay=7200s interrupted=yes decision=holdAndWaitOriginal ranked=[] unviable=[south-link-highway-bus:duration, north-link-detour-via-taipei:duration, south-link-wait-original:duration]",
        ),
        TimetableAnomalyVerificationCase(
            id = "C14",
            scenarioId = "S10",
            input = TimetableAnomalyCaseInput.Anomaly(
                listOf(
                    TimetableAnomalyObservation.turnaround("trtc-r-xiangshan-0812", 29_550L, 150L, 29_640L),
                ),
            ),
            expected = "C14 anomaly severity=advisory count=1 maxImpact=60s [terminalTurnaroundShortfall trtc-r-xiangshan-0812 impact=60s]",
        ),
        TimetableAnomalyVerificationCase(
            id = "C15",
            scenarioId = "S11",
            input = TimetableAnomalyCaseInput.Anomaly(
                listOf(
                    TimetableAnomalyObservation.transfer("mtr-tsing-yi-tcl-ael-0820", 30_300L, 60L, 30_030L, 20L),
                ),
            ),
            expected = "C15 anomaly severity=warning count=1 maxImpact=310s [missedTransferCascade mtr-tsing-yi-tcl-ael-0820 impact=310s]",
        ),
        TimetableAnomalyVerificationCase(
            id = "C16",
            scenarioId = "S12",
            input = TimetableAnomalyCaseInput.Anomaly(
                listOf(
                    TimetableAnomalyObservation.stall("vr-commuter-p-0745", 600L, false),
                    TimetableAnomalyObservation.bunching("vr-commuter-p-0752", 600L, 180L),
                    TimetableAnomalyObservation.transfer("vr-pasila-p-to-ic-0738", 27_400L, 240L, 27_300L, 60L),
                    TimetableAnomalyObservation.stall("vr-commuter-i-0748-platform", 900L, true),
                ),
            ),
            expected = "C16 anomaly severity=critical count=3 maxImpact=600s [prolongedSectionStall vr-commuter-p-0745 impact=600s lead=0s; headwayBunching vr-commuter-p-0752 headway=300‰ impact=420s; missedTransferCascade vr-pasila-p-to-ic-0738 impact=280s]",
        ),
    )
}

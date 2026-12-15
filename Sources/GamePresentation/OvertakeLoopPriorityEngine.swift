// Decision 1545 (OVERTAKE-LOOP-PRIORITY-SPEC): pure deterministic integer
// evaluation engine over ``OvertakeLoopPrioritySpec``.
//
// Zero floating point, zero clock, zero randomness, zero UI frameworks:
// identical integer inputs yield byte-for-byte identical ``OvertakeDecisionResult``
// values across macOS, iOS, Linux, and the independent Python auditor
// `tools/real-timetables/overtake_loop_priority_audit.py`.

import Foundation

/// One mismatch reported by ``OvertakeLoopPriorityEngine/auditStandardCases()``.
public struct OvertakeAuditMismatch: Codable, Hashable, Sendable {
    public let caseID: String
    public let expected: String
    public let actual: String

    public init(caseID: String, expected: String, actual: String) {
        self.caseID = caseID
        self.expected = expected
        self.actual = actual
    }
}

/// Summary report returned by ``OvertakeLoopPriorityEngine/auditStandardCases()``.
public struct OvertakeAuditReport: Codable, Hashable, Sendable {
    public let totalCases: Int
    public let passedCases: Int
    public let mismatches: [OvertakeAuditMismatch]
    public let digestHex: String

    public var isAllPassed: Bool {
        mismatches.isEmpty && passedCases == totalCases
    }

    public init(
        totalCases: Int,
        passedCases: Int,
        mismatches: [OvertakeAuditMismatch],
        digestHex: String
    ) {
        self.totalCases = totalCases
        self.passedCases = passedCases
        self.mismatches = mismatches
        self.digestHex = digestHex
    }
}

/// Pure deterministic evaluator for mixed-traffic overtake, cross-platform
/// timed transfer, siding effective length, and pocket-siding deadlock guards.
public enum OvertakeLoopPriorityEngine {
    private typealias Spec = OvertakeLoopPrioritySpec

    // FNV-1a 64-bit parameters for deterministic cross-language case digest.
    private static let fnvOffsetBasis: UInt64 = 14_695_981_039_346_656_037
    private static let fnvPrime: UInt64 = 1_099_511_628_211

    // MARK: - Exact Integer Math Helpers

    /// Exact integer ceiling runtime (`s`) from distance (`m`) and speed (`km/h`).
    /// Formula (`exactMath`): `ceil(distanceM * 3600 / (speedKmh * 1000))`.
    public static func derivedRunTimeSec(distanceM: Int, speedKmh: Int) -> Int {
        let numerator = distanceM * Spec.secondsPerHour
        let denominator = speedKmh * Spec.metersPerKilometer
        return (numerator + denominator - 1) / denominator
    }

    /// Integer siding occupancy in permille (`0...1000`).
    /// Stations with `sidingTracks == 0` report `1000` (no siding capacity).
    public static func sidingOccupancyPermille(for station: StationRefugeProfile) -> Int {
        guard station.sidingTracks > 0 else { return Spec.permilleDenominator }
        return (station.occupiedSidingTracks * Spec.permilleDenominator) / station.sidingTracks
    }

    /// Whether a station's track counts and occupancy values are self-consistent.
    public static func isValidStationTopology(_ station: StationRefugeProfile) -> Bool {
        guard station.totalTracks > 0 else { return false }
        guard station.mainTracks > 0 else { return false }
        guard station.sidingTracks >= 0 else { return false }
        guard station.mainTracks + station.sidingTracks == station.totalTracks else { return false }
        guard station.occupiedMainTracks >= 0 && station.occupiedMainTracks <= station.mainTracks else { return false }
        guard station.occupiedSidingTracks >= 0 && station.occupiedSidingTracks <= station.sidingTracks else { return false }
        guard station.sidingEffectiveLengthM >= 0 else { return false }
        if station.sidingTracks == 0 && station.sidingEffectiveLengthM > 0 { return false }
        return true
    }

    /// Whether `station` can safely accept a consist of `trainLengthM` into a
    /// free siding while keeping at least `minEmergencyMainTracks` unobstructed.
    public static func canStationAcceptSidingRefuge(
        station: StationRefugeProfile,
        trainLengthM: Int
    ) -> Bool {
        let freeMain = station.mainTracks - station.occupiedMainTracks
        guard freeMain >= Spec.minEmergencyMainTracks else { return false }
        guard station.sidingTracks > 0 else { return false }
        guard sidingOccupancyPermille(for: station) < Spec.pocketSidingLockoutThresholdPermille else { return false }
        return trainLengthM <= station.sidingEffectiveLengthM
    }

    // MARK: - Core Evaluation

    /// Pure deterministic overtake and siding priority evaluation.
    public static func evaluate(_ input: OvertakeEvaluationInput) -> OvertakeDecisionResult {
        // Step 0: Strict input validation in fixed deterministic order.
        if let validationFlag = firstValidationFailure(for: input) {
            return OvertakeDecisionResult(
                statusCode: .rejectedInvalidInput,
                selectedAction: .rejectInput,
                slowExtraHoldSec: 0,
                expressClearMarginSec: 0,
                flags: [validationFlag]
            )
        }

        // Step 1: Exact integer kinematics (escape vs refuge margin).
        let slowRunSec = input.slowRunToNextRefugeSec > 0
            ? input.slowRunToNextRefugeSec
            : derivedRunTimeSec(distanceM: input.distanceToNextRefugeM, speedKmh: input.slowAvgSpeedKmh)
        let expressRunSec = input.expressRunToNextRefugeSec > 0
            ? input.expressRunToNextRefugeSec
            : derivedRunTimeSec(distanceM: input.distanceToNextRefugeM, speedKmh: input.expressAvgSpeedKmh)

        let expressDepartureOffsetSec = input.currentLeadSec + input.expressDwellAtCurrentStationSec
        let catchUpLossSec = slowRunSec - expressRunSec
        let expressClearMarginSec = expressDepartureOffsetSec - catchUpLossSec - input.minHeadwaySec - input.switchClearanceSec

        var flags: [OvertakeDecisionFlag] = []

        // Heavy freight continuous climb priority bonus (never overrides negative margin).
        let climbBonusApplied =
            input.slowTrainClass == .freightHeavy &&
            input.climbGradePermille >= Spec.heavyFreightMinClimbGradePermille &&
            input.climbLengthM >= Spec.heavyFreightMinClimbLengthM
        if climbBonusApplied {
            flags.append(.heavyFreightClimbPriorityApplied)
        }
        let effectivePassAheadThresholdSec = climbBonusApplied
            ? max(0, input.passAheadMarginSec - Spec.heavyFreightClimbPriorityBonusSec)
            : input.passAheadMarginSec
        let canEscapeKinematically =
            expressClearMarginSec >= effectivePassAheadThresholdSec &&
            expressClearMarginSec >= 0

        // Step 2: Emergency main track preservation at current station.
        let current = input.currentStation
        let currentFreeMain = current.mainTracks - current.occupiedMainTracks
        if currentFreeMain < Spec.minEmergencyMainTracks {
            flags.append(.emergencyMainTrackViolated)
            return OvertakeDecisionResult(
                statusCode: .rejectedNoEmergencyMainTrack,
                selectedAction: .holdAtUpstreamStation,
                slowExtraHoldSec: 0,
                expressClearMarginSec: expressClearMarginSec,
                flags: flags
            )
        }

        // Step 3: Current station siding eligibility and cross-platform transfer check.
        let currentHasSiding = current.sidingTracks > 0
        let currentOccupancy = sidingOccupancyPermille(for: current)
        let currentSidingFull = !currentHasSiding || currentOccupancy >= Spec.pocketSidingLockoutThresholdPermille
        let currentFitsLength = currentHasSiding && (input.slowTrainLengthM <= current.sidingEffectiveLengthM)
        let currentCanTimedTransfer =
            current.isDoubleIslandPlatform &&
            current.totalTracks >= Spec.doubleIslandMinTracks &&
            input.expressStopsAtCurrentStation &&
            !input.slowTrainClass.isFreight &&
            input.currentLeadSec >= 0

        let baselineRefugeHoldSec = max(0, expressDepartureOffsetSec) + Spec.refugeReentryHeadwaySec

        // Case 1: Requested cross-platform timed transfer can be guaranteed at current station.
        if input.requestTimedTransfer && currentHasSiding && currentFitsLength && !currentSidingFull && currentCanTimedTransfer {
            let transferReadyDepSec = input.currentLeadSec + Spec.timedTransferWindowSec
            let holdSec = max(transferReadyDepSec, baselineRefugeHoldSec)
            flags.append(.crossPlatformTransferGuaranteed)
            if holdSec > Spec.maxUpstreamHoldSec {
                flags.append(.excessiveHoldWarning)
            }
            return OvertakeDecisionResult(
                statusCode: .okTimedTransferRefuge,
                selectedAction: .timedTransferRefuge,
                slowExtraHoldSec: holdSec,
                expressClearMarginSec: expressClearMarginSec,
                flags: flags
            )
        }

        // Case 2: Slow train has sufficient clearance margin to escape ahead.
        if canEscapeKinematically {
            if input.requestTimedTransfer {
                if !currentCanTimedTransfer {
                    flags.append(.timedTransferBroken)
                }
                if !currentHasSiding {
                    flags.append(.noSidingAvailable)
                } else {
                    if !currentFitsLength {
                        flags.append(.sidingLengthExceeded)
                    }
                    if currentSidingFull {
                        flags.append(.sidingFullLockout)
                        if current.isPocketSiding {
                            flags.append(.pocketSidingBlocked)
                        }
                    }
                }
            }
            return OvertakeDecisionResult(
                statusCode: .okEscapeAhead,
                selectedAction: .escapeToNextRefuge,
                slowExtraHoldSec: 0,
                expressClearMarginSec: expressClearMarginSec,
                flags: flags
            )
        }

        // Case 3: Escape margin insufficient -> slow train must yield.
        // Subcase 3a: Current station siding is free and fits consist length.
        if currentHasSiding && currentFitsLength && !currentSidingFull {
            if input.requestTimedTransfer {
                flags.append(.timedTransferBroken)
                if baselineRefugeHoldSec > Spec.maxUpstreamHoldSec {
                    flags.append(.excessiveHoldWarning)
                }
                return OvertakeDecisionResult(
                    statusCode: .degradedTransferBrokenToPassRefuge,
                    selectedAction: .passThroughRefuge,
                    slowExtraHoldSec: baselineRefugeHoldSec,
                    expressClearMarginSec: expressClearMarginSec,
                    flags: flags
                )
            }
            if baselineRefugeHoldSec > Spec.maxUpstreamHoldSec {
                flags.append(.excessiveHoldWarning)
            }
            return OvertakeDecisionResult(
                statusCode: .okPassThroughRefuge,
                selectedAction: .passThroughRefuge,
                slowExtraHoldSec: baselineRefugeHoldSec,
                expressClearMarginSec: expressClearMarginSec,
                flags: flags
            )
        }

        // Subcase 3b: Consist length exceeds current station's siding effective length.
        if currentHasSiding && !currentFitsLength {
            if input.requestTimedTransfer {
                flags.append(.timedTransferBroken)
            }
            flags.append(.sidingLengthExceeded)
            if currentSidingFull {
                flags.append(.sidingFullLockout)
                if current.isPocketSiding {
                    flags.append(.pocketSidingBlocked)
                }
            }
            if let next = input.nextRefugeStation,
               canStationAcceptSidingRefuge(station: next, trainLengthM: input.slowTrainLengthM) {
                flags.append(.skipShortSidingToFarStation)
                if expressClearMarginSec < 0 {
                    flags.append(.expressCautionedBehindFreight)
                }
                return OvertakeDecisionResult(
                    statusCode: .okSkipShortSidingToNext,
                    selectedAction: .skipToNextLongSiding,
                    slowExtraHoldSec: 0,
                    expressClearMarginSec: expressClearMarginSec,
                    flags: flags
                )
            }
            if baselineRefugeHoldSec > Spec.maxUpstreamHoldSec {
                flags.append(.excessiveHoldWarning)
            }
            return OvertakeDecisionResult(
                statusCode: .rejectedAllSidingsExceededLength,
                selectedAction: .holdAtUpstreamStation,
                slowExtraHoldSec: baselineRefugeHoldSec,
                expressClearMarginSec: expressClearMarginSec,
                flags: flags
            )
        }

        // Subcase 3c: No siding or siding full (pocket-siding deadlock lockout -> hold upstream).
        if input.requestTimedTransfer {
            flags.append(.timedTransferBroken)
        }
        if !currentHasSiding {
            flags.append(.noSidingAvailable)
        } else {
            flags.append(.sidingFullLockout)
            if current.isPocketSiding {
                flags.append(.pocketSidingBlocked)
            }
        }
        if baselineRefugeHoldSec > Spec.maxUpstreamHoldSec {
            flags.append(.excessiveHoldWarning)
        }
        return OvertakeDecisionResult(
            statusCode: .okUpstreamHoldDeadlockGuard,
            selectedAction: .holdAtUpstreamStation,
            slowExtraHoldSec: baselineRefugeHoldSec,
            expressClearMarginSec: expressClearMarginSec,
            flags: flags
        )
    }

    // MARK: - Canonical Formatting & Standard Audit

    /// Stable single-line canonical summary shared across Swift, tests, docs, and Python audit.
    public static func canonicalSummary(for result: OvertakeDecisionResult) -> String {
        let renderedFlags = result.flags.isEmpty
            ? "none"
            : result.flags.map(\.rawValue).joined(separator: ",")
        return "status=\(result.statusCode.rawValue)|action=\(result.selectedAction.rawValue)|hold=\(result.slowExtraHoldSec)|margin=\(result.expressClearMarginSec)|flags=\(renderedFlags)"
    }

    /// Evaluates every case in ``OvertakeLoopPrioritySpec/standardAuditCases``
    /// and verifies exact canonical summaries plus 64-bit FNV-1a digest.
    public static func auditStandardCases() -> OvertakeAuditReport {
        let cases = Spec.standardAuditCases
        var mismatches: [OvertakeAuditMismatch] = []
        var summaries: [String] = []
        summaries.reserveCapacity(cases.count)

        for auditCase in cases {
            let result = evaluate(auditCase.input)
            let actual = canonicalSummary(for: result)
            summaries.append("\(auditCase.id):\(actual)")
            if actual != auditCase.expectedSummary {
                mismatches.append(
                    OvertakeAuditMismatch(
                        caseID: auditCase.id,
                        expected: auditCase.expectedSummary,
                        actual: actual
                    )
                )
            }
        }

        let joined = summaries.joined(separator: "\n")
        let digest = hex16(fnv1a64(utf8: joined))
        return OvertakeAuditReport(
            totalCases: cases.count,
            passedCases: cases.count - mismatches.count,
            mismatches: mismatches,
            digestHex: digest
        )
    }

    /// 64-bit FNV-1a hash of a UTF-8 string, rendered as 16 lowercase hex digits.
    public static func fnv1a64Hex(_ text: String) -> String {
        hex16(fnv1a64(utf8: text))
    }

    // MARK: - Private Helpers

    private static func firstValidationFailure(for input: OvertakeEvaluationInput) -> OvertakeDecisionFlag? {
        if input.slowTrainLengthM <= 0 { return .invalidTrainLength }
        if input.distanceToNextRefugeM <= 0 { return .invalidDistance }
        if input.slowRunToNextRefugeSec < 0
            || input.expressRunToNextRefugeSec < 0
            || input.slowAvgSpeedKmh <= 0
            || input.expressAvgSpeedKmh <= 0 {
            return .invalidSpeedOrRunTime
        }
        if input.minHeadwaySec <= 0
            || input.passAheadMarginSec < 0
            || input.switchClearanceSec < 0
            || input.slowScheduledDwellSec < 0
            || input.expressDwellAtCurrentStationSec < 0 {
            return .invalidTimingParameter
        }
        if input.climbGradePermille < 0 || input.climbLengthM < 0 {
            return .invalidGradeParameter
        }
        if !isValidStationTopology(input.currentStation) {
            return .invalidStationTopology
        }
        if let next = input.nextRefugeStation, !isValidStationTopology(next) {
            return .invalidStationTopology
        }
        return nil
    }

    private static func fnv1a64(utf8 text: String) -> UInt64 {
        var hash = fnvOffsetBasis
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* fnvPrime
        }
        return hash
    }

    private static func hex16(_ value: UInt64) -> String {
        let digits = Array("0123456789abcdef")
        var out: [Character] = []
        out.reserveCapacity(16)
        for shift in stride(from: 60, through: 0, by: -4) {
            out.append(digits[Int((value >> UInt64(shift)) & 0xF)])
        }
        return String(out)
    }
}

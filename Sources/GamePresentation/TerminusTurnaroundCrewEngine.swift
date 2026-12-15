import Foundation

// Decision 1543: the arithmetic of the terminus turnaround contract
// (TERMINUS-TURNAROUND-CREW-SPEC). Pure functions of their input: the same
// input gives the same result on every platform. Whole numbers only;
// every division is a ceiling written in integers.

/// One worked case run again: its expected line, the line the engine
/// gives now, and whether they are the same.
public struct TerminusTurnaroundAuditOutcome: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let expectedLine: String
    public let actualLine: String

    public var passed: Bool { expectedLine == actualLine }

    public init(id: String, expectedLine: String, actualLine: String) {
        self.id = id
        self.expectedLine = expectedLine
        self.actualLine = actualLine
    }
}

/// The turnaround engine.
public enum TerminusTurnaroundCrewEngine {
    private typealias Spec = TerminusTurnaroundCrewSpec

    // MARK: Rule 1, the parts of a turnaround

    /// `cars × carLengthM`.
    public static func trainLengthM(cars: Int, stockClass: TerminusTurnaroundStockClass) -> Int {
        cars * Spec.profile(for: stockClass).carLengthM
    }

    /// `ceil(trainLengthM × 1000 / crewWalkSpeedPermilleMps)`: the driver's
    /// walk from one cab to the other.
    public static func crewWalkSec(trainLengthM: Int) -> Int {
        (trainLengthM * Spec.permilleScale + Spec.crewWalkSpeedPermilleMps - 1) / Spec.crewWalkSpeedPermilleMps
    }

    /// The same driver walking to the other cab and setting it up.
    public static func sameDriverEndChangeSec(trainLengthM: Int) -> Int {
        crewWalkSec(trainLengthM: trainLengthM) + Spec.cabLockSetupSec
    }

    /// What a relay driver at the other end saves over the walk.
    public static func relaySavingSec(trainLengthM: Int) -> Int {
        sameDriverEndChangeSec(trainLengthM: trainLengthM) - Spec.relayHandoffSec
    }

    /// `deboardClearanceSec + max(endChangeSec, cabinTurnaroundSec)`: the
    /// driver and the cleaners work at the same time once the platform is
    /// clear, and the train leaves when both are done.
    public static func requiredTurnaroundSec(deboardClearanceSec: Int, endChangeSec: Int, cabinTurnaroundSec: Int) -> Int {
        deboardClearanceSec + max(endChangeSec, cabinTurnaroundSec)
    }

    // MARK: Validation

    /// Why the input cannot be decided; empty when it can.
    public static func validationFlags(_ input: TerminusTurnaroundInput) -> [TurnaroundFlag] {
        var flags: [TurnaroundFlag] = []
        if input.cars <= 0 { flags.append(.invalidCars) }
        let times = [input.scheduledTurnaroundSec, input.crewOnDutySec, input.returnRunSec, input.faultHoldSec,
                     input.reliefCrewEtaSec ?? 0]
        if times.contains(where: { $0 < 0 }) { flags.append(.invalidTime) }
        if input.standbyRelayCrew < 0 || input.reserveCars < 0 { flags.append(.invalidCount) }
        if input.platformHoldLimitSec <= 0 { flags.append(.invalidHoldLimit) }
        if input.platformLengthM <= 0 {
            flags.append(.noPlatform)
        } else if input.cars > 0 && trainLengthM(cars: input.cars, stockClass: input.stockClass) > input.platformLengthM {
            flags.append(.trainLongerThanPlatform)
        }
        return flags
    }

    // MARK: Rules 1 to 3

    /// The decision for one train.
    public static func evaluate(_ input: TerminusTurnaroundInput) -> TurnaroundDecisionResult {
        let invalid = validationFlags(input)
        if !invalid.isEmpty {
            return TurnaroundDecisionResult(statusCode: .rejected, selectedAction: nil, trainLengthM: 0,
                                            deboardClearanceSec: 0, endChangeSec: 0, cabinTurnaroundSec: 0,
                                            requiredTurnaroundSec: 0, availableBufferSec: 0, recoveredSec: 0,
                                            outboundDelaySec: 0, platformHoldSec: 0, flags: ordered(invalid))
        }
        let profile = Spec.profile(for: input.stockClass)
        let length = trainLengthM(cars: input.cars, stockClass: input.stockClass)
        let walk = sameDriverEndChangeSec(trainLengthM: length)
        let deboard = profile.deboardClearanceSec
        let cabinFull = profile.cabinFullSec
        let buffer = input.scheduledTurnaroundSec - input.arrivalDelaySec
        let sameDriver = input.endChangePlan == .sameDriverWalk
        var flags: [TurnaroundFlag] = []

        // The plan as the timetable has it.
        var endChange = sameDriver ? walk : Spec.relayHandoffSec
        let planned = requiredTurnaroundSec(deboardClearanceSec: deboard, endChangeSec: endChange, cabinTurnaroundSec: cabinFull)

        // Rule 3, the crew: a driver who would pass the duty limit on the run back is relieved.
        var relayed = !sameDriver
        var crewForReturn = true
        if sameDriver && input.crewOnDutySec + max(planned, buffer) + input.returnRunSec > profile.maxContinuousDutySec {
            flags.append(.crewDutyLimit)
            if input.standbyRelayCrew >= 1 {
                endChange = Spec.relayHandoffSec
                relayed = true
                flags.append(.crewReliefAssigned)
            } else if let eta = input.reliefCrewEtaSec {
                endChange = eta + Spec.relayHandoffSec
                relayed = true
                flags.append(.reliefCrewCalled)
            } else {
                crewForReturn = false
                flags.append(.noReliefCrew)
            }
        }

        // Rule 2, a late arrival: first the standby driver, then the minor cleaning.
        var cabin = cabinFull
        let base = requiredTurnaroundSec(deboardClearanceSec: deboard, endChangeSec: endChange, cabinTurnaroundSec: cabin)
        var measures = false
        if crewForReturn {
            if base > buffer && !relayed && input.standbyRelayCrew >= 1
                && deboard + max(Spec.relayHandoffSec, cabin) < base {
                endChange = Spec.relayHandoffSec
                flags.append(.crewRelaySwap)
                measures = true
            }
            let afterRelay = deboard + max(endChange, cabin)
            if afterRelay > buffer && profile.cabinMinorSec > 0 {
                if input.arrivalDelaySec <= Spec.cleaningSkipDelayCapSec {
                    let shortened = min(cabinFull, max(profile.cabinEssentialSec, endChange, buffer - deboard))
                    if shortened < cabinFull {
                        cabin = shortened
                        flags.append(.minorCleaningSkipped)
                        measures = true
                    }
                } else {
                    flags.append(.cleaningSkipCapExceeded)
                }
            }
        }
        let required = requiredTurnaroundSec(deboardClearanceSec: deboard, endChangeSec: endChange, cabinTurnaroundSec: cabin)
        if input.faultHoldSec > 0 { flags.append(.faultHold) }
        let ready = required + input.faultHoldSec

        // Rule 3, the platform: turn in place, or clear it.
        func clearPlatform() -> Int {
            if input.pocketSidingFree {
                flags.append(.shuntedToPocket)
                return deboard + Spec.pocketShuntSec
            }
            flags.append(.deadheadToDepot)
            return deboard + endChange
        }
        let status: TurnaroundStatusCode
        let action: TurnaroundAction
        var outbound = 0
        var hold: Int
        if !crewForReturn {
            hold = clearPlatform()
            status = .returnRunCancelled
            action = .cancelReturnRunWithNotice
        } else {
            hold = max(ready, buffer)
            if hold <= input.platformHoldLimitSec {
                action = .turnbackInPlace
                outbound = max(0, ready - buffer)
                status = outbound > 0 ? .delayedOutbound : (measures ? .recovered : .onTime)
            } else {
                flags.append(.holdLimitExceeded)
                var reserveFits = false
                if input.pocketSidingFree && input.reserveCars > 0 {
                    if input.reserveCars * Spec.permilleScale < input.cars * Spec.minReserveFormationPermille {
                        flags.append(.reserveTooShort)
                    } else if input.reserveCars * profile.carLengthM > input.platformLengthM {
                        flags.append(.reserveTooLong)
                    } else {
                        reserveFits = true
                    }
                }
                hold = clearPlatform()
                if reserveFits {
                    if input.reserveCars < input.cars { flags.append(.reducedFormation) }
                    status = .reserveSubstituted
                    action = .shuntToPocketAndDispatchReserve
                    outbound = max(0, deboard + Spec.pocketShuntSec + Spec.reserveEntrySec - buffer)
                } else {
                    status = .returnRunCancelled
                    action = .cancelReturnRunWithNotice
                }
            }
        }
        return TurnaroundDecisionResult(statusCode: status, selectedAction: action, trainLengthM: length,
                                        deboardClearanceSec: deboard, endChangeSec: endChange, cabinTurnaroundSec: cabin,
                                        requiredTurnaroundSec: required, availableBufferSec: buffer,
                                        recoveredSec: base - required, outboundDelaySec: outbound,
                                        platformHoldSec: hold, flags: ordered(flags))
    }

    /// The flags in ``TurnaroundFlag``'s order, each once.
    static func ordered(_ flags: [TurnaroundFlag]) -> [TurnaroundFlag] {
        TurnaroundFlag.allCases.filter { flags.contains($0) }
    }

    // MARK: Output

    /// The one-line form of a result, as the decision and the audit print it.
    public static func canonicalSummary(id: String, result r: TurnaroundDecisionResult) -> String {
        let flags = r.flags.isEmpty ? "-" : r.flags.map(\.rawValue).joined(separator: ",")
        return "\(id) status=\(r.statusCode.rawValue) action=\(r.selectedAction?.rawValue ?? "-") "
            + "length=\(r.trainLengthM) deboard=\(r.deboardClearanceSec) endChange=\(r.endChangeSec) "
            + "cabin=\(r.cabinTurnaroundSec) required=\(r.requiredTurnaroundSec) buffer=\(r.availableBufferSec) "
            + "recovered=\(r.recoveredSec) outbound=\(r.outboundDelaySec) hold=\(r.platformHoldSec) flags=\(flags)"
    }

    /// The line a worked case gives now.
    public static func canonicalSummary(for auditCase: TerminusTurnaroundAuditCase) -> String {
        canonicalSummary(id: auditCase.id, result: evaluate(auditCase.input))
    }

    /// Every worked case run again against its expected line.
    public static func auditStandardCases() -> [TerminusTurnaroundAuditOutcome] {
        Spec.standardAuditCases.map {
            TerminusTurnaroundAuditOutcome(id: $0.id, expectedLine: $0.expectedLine, actualLine: canonicalSummary(for: $0))
        }
    }
}

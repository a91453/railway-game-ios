import Foundation

// Decision 1543: the terminus turnaround contract: how long a train needs
// at a terminus platform before it can run back (the platform cleared, the
// driver changing ends or a relay driver taking over, the cabin cleaned and
// the seats turned), what a late arrival does to the run back, and when a
// train that would hold the platform too long is shunted into a pocket
// siding, replaced by a reserve set or has its run back cancelled
// (TERMINUS-TURNAROUND-CREW-SPEC).
//
// Only values here: the constants, the twelve terminus situations of
// Tokyo, Kansai, Taiwan and Helsinki, and the sixteen worked cases with
// their exact output lines. The arithmetic is in
// `TerminusTurnaroundCrewEngine`. Every quantity is an integer: times in
// seconds (`Sec`), lengths in metres (`M`), formations in cars, crew in
// people and ratios in thousandths (`Permille`). Nothing in the game reads
// these rules yet; GameCore, its timetables and its saves are not changed.

/// The four kinds of train a terminus turns, each with its own cleaning,
/// clearance and duty values.
public enum TerminusTurnaroundStockClass: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    /// A city commuter or metro train: the driver changes ends, the cabin
    /// gets a quick sweep, nothing is turned.
    case urbanCommuter
    /// A Taiwan Railway local (區間車): a short sweep and a litter round.
    case traLocal
    /// A Taiwan Railway reserved-seat express (新自強 EMU3000, 普悠瑪):
    /// every seat turned to face the way back, a full clean.
    case traReserved
    /// A Japanese limited express or airport express (特急, はるか): the
    /// seats turned and the cabin cleaned by a team in a few minutes.
    case limitedExpress
}

/// How the driver of the run back reaches the other cab.
public enum TerminusTurnaroundEndChangePlan: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    /// The arriving driver walks the length of the train to the other cab.
    case sameDriverWalk
    /// The timetable already has a driver waiting at the other end.
    case rosteredRelay
}

/// Where a number comes from.
public enum TerminusTurnaroundProvenance: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    /// Follows from the other numbers; not to be tuned.
    case exactMath
    /// The project's own starting value, to be tuned against real operations.
    case gameDefault
}

/// The unit a number is counted in.
public enum TerminusTurnaroundUnit: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case s
    case m
    case cars
    case crew
    case permille
}

/// One named constant of the contract.
public struct TerminusTurnaroundConstant: Sendable, Equatable, Hashable, Codable {
    public let name: String
    public let value: Int
    public let unit: TerminusTurnaroundUnit
    public let provenance: TerminusTurnaroundProvenance

    public init(name: String, value: Int, unit: TerminusTurnaroundUnit, provenance: TerminusTurnaroundProvenance) {
        self.name = name
        self.value = value
        self.unit = unit
        self.provenance = provenance
    }
}

/// One stock class's values, gathered from the constants.
public struct TerminusTurnaroundStockProfile: Sendable, Equatable, Hashable, Codable {
    public let stockClass: TerminusTurnaroundStockClass
    public let carLengthM: Int
    public let deboardClearanceSec: Int
    /// The whole cabin turnaround: cleaning and, where there are reserved
    /// seats, turning them.
    public let cabinFullSec: Int
    /// The part of ``cabinFullSec`` that may be left out for a late train.
    public let cabinMinorSec: Int
    /// The longest a driver may be on duty without a break.
    public let maxContinuousDutySec: Int

    /// The part of the cabin turnaround that is never left out.
    public var cabinEssentialSec: Int { cabinFullSec - cabinMinorSec }

    public init(stockClass: TerminusTurnaroundStockClass, carLengthM: Int, deboardClearanceSec: Int, cabinFullSec: Int,
                cabinMinorSec: Int, maxContinuousDutySec: Int) {
        self.stockClass = stockClass
        self.carLengthM = carLengthM
        self.deboardClearanceSec = deboardClearanceSec
        self.cabinFullSec = cabinFullSec
        self.cabinMinorSec = cabinMinorSec
        self.maxContinuousDutySec = maxContinuousDutySec
    }
}

/// One train arriving at a terminus and what the terminus has for it.
public struct TerminusTurnaroundInput: Sendable, Equatable, Hashable, Codable {
    public let stockClass: TerminusTurnaroundStockClass
    /// The formation, in cars; must be at least 1.
    public let cars: Int
    /// The platform's usable length; `0` when the terminus has no platform.
    public let platformLengthM: Int
    /// The timetable's time from arrival to the run back's departure.
    public let scheduledTurnaroundSec: Int
    /// How late the train arrived; negative when early.
    public let arrivalDelaySec: Int
    public let endChangePlan: TerminusTurnaroundEndChangePlan
    /// Spare drivers on call at the terminus, in crew.
    public let standbyRelayCrew: Int
    /// How long the arriving driver has been on duty without a break.
    public let crewOnDutySec: Int
    /// The run back's running time.
    public let returnRunSec: Int
    /// When the arriving driver must be relieved and nobody is on call:
    /// seconds after the platform clears until a relief driver reaches
    /// the cab of the run back; `nil` when nobody is coming.
    public let reliefCrewEtaSec: Int?
    /// A fault or inspection the train must have before it runs in
    /// service again; `0` when there is none. The train can still be moved
    /// at shunting speed.
    public let faultHoldSec: Int
    /// The longest the platform can be held before the next train needs
    /// it (`maxTerminusPlatformHoldSec`).
    public let platformHoldLimitSec: Int
    /// Whether a pocket or turning siding beyond the platform is free.
    public let pocketSidingFree: Bool
    /// The cars of a reserve set ready in the depot; `0` when there is none.
    public let reserveCars: Int

    public init(stockClass: TerminusTurnaroundStockClass, cars: Int, platformLengthM: Int, scheduledTurnaroundSec: Int,
                arrivalDelaySec: Int, endChangePlan: TerminusTurnaroundEndChangePlan, standbyRelayCrew: Int,
                crewOnDutySec: Int, returnRunSec: Int, reliefCrewEtaSec: Int?, faultHoldSec: Int,
                platformHoldLimitSec: Int, pocketSidingFree: Bool, reserveCars: Int) {
        self.stockClass = stockClass
        self.cars = cars
        self.platformLengthM = platformLengthM
        self.scheduledTurnaroundSec = scheduledTurnaroundSec
        self.arrivalDelaySec = arrivalDelaySec
        self.endChangePlan = endChangePlan
        self.standbyRelayCrew = standbyRelayCrew
        self.crewOnDutySec = crewOnDutySec
        self.returnRunSec = returnRunSec
        self.reliefCrewEtaSec = reliefCrewEtaSec
        self.faultHoldSec = faultHoldSec
        self.platformHoldLimitSec = platformHoldLimitSec
        self.pocketSidingFree = pocketSidingFree
        self.reserveCars = reserveCars
    }
}

/// The overall outcome of a turnaround.
public enum TurnaroundStatusCode: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    /// Turned in place and leaves on time with nothing given up.
    case onTime
    /// Turned in place and leaves on time thanks to a relay driver or a
    /// shortened clean.
    case recovered
    /// Turned in place and leaves late.
    case delayedOutbound
    /// Shunted into the pocket siding; a reserve set runs back instead.
    case reserveSubstituted
    /// The run back is cancelled and passengers are told.
    case returnRunCancelled
    /// The input is impossible; nothing was decided.
    case rejected
}

/// What the terminus does with the train.
public enum TurnaroundAction: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case turnbackInPlace
    case shuntToPocketAndDispatchReserve
    case cancelReturnRunWithNotice
}

/// Why a result is as it is. A result lists its flags in this order.
public enum TurnaroundFlag: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case invalidCars
    case invalidTime
    case invalidCount
    case invalidHoldLimit
    case noPlatform
    case trainLongerThanPlatform
    case crewDutyLimit
    case crewReliefAssigned
    case reliefCrewCalled
    case noReliefCrew
    case crewRelaySwap
    case minorCleaningSkipped
    case cleaningSkipCapExceeded
    case faultHold
    case holdLimitExceeded
    case shuntedToPocket
    case deadheadToDepot
    case reducedFormation
    case reserveTooShort
    case reserveTooLong
}

/// The decision for one train, and the parts it was added up from.
public struct TurnaroundDecisionResult: Sendable, Equatable, Hashable, Codable {
    public let statusCode: TurnaroundStatusCode
    /// `nil` only when the input was rejected.
    public let selectedAction: TurnaroundAction?
    public let trainLengthM: Int
    public let deboardClearanceSec: Int
    /// The time until the driver of the run back is ready in its cab.
    public let endChangeSec: Int
    /// The cabin turnaround actually done.
    public let cabinTurnaroundSec: Int
    /// `deboardClearanceSec + max(endChangeSec, cabinTurnaroundSec)`.
    public let requiredTurnaroundSec: Int
    /// `scheduledTurnaroundSec − arrivalDelaySec`; negative when the train
    /// arrived after its run back should have left.
    public let availableBufferSec: Int
    /// What the relay driver and the shortened clean won back.
    public let recoveredSec: Int
    /// How late the run back leaves; `0` when cancelled.
    public let outboundDelaySec: Int
    /// How long the train holds the platform from its arrival.
    public let platformHoldSec: Int
    public let flags: [TurnaroundFlag]

    public init(statusCode: TurnaroundStatusCode, selectedAction: TurnaroundAction?, trainLengthM: Int,
                deboardClearanceSec: Int, endChangeSec: Int, cabinTurnaroundSec: Int, requiredTurnaroundSec: Int,
                availableBufferSec: Int, recoveredSec: Int, outboundDelaySec: Int, platformHoldSec: Int,
                flags: [TurnaroundFlag]) {
        self.statusCode = statusCode
        self.selectedAction = selectedAction
        self.trainLengthM = trainLengthM
        self.deboardClearanceSec = deboardClearanceSec
        self.endChangeSec = endChangeSec
        self.cabinTurnaroundSec = cabinTurnaroundSec
        self.requiredTurnaroundSec = requiredTurnaroundSec
        self.availableBufferSec = availableBufferSec
        self.recoveredSec = recoveredSec
        self.outboundDelaySec = outboundDelaySec
        self.platformHoldSec = platformHoldSec
        self.flags = flags
    }
}

/// The region a situation is set in.
public enum TerminusTurnaroundRegion: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case tokyo
    case kansai
    case taiwan
    case helsinki
}

/// Which rule a situation exercises.
public enum TerminusTurnaroundFocus: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    /// Rule 1: the turnaround's parts.
    case turnaroundBreakdown
    /// Rule 2: a late arrival and what can be won back.
    case delayCompression
    /// Rule 3: a driver at the end of his or her duty.
    case crewDuty
    /// Rule 3: a train that would hold the platform too long.
    case platformHold
    /// Input the engine refuses.
    case inputValidation
}

/// One real-world terminus situation and the worked cases that pin it.
public struct TerminusTurnaroundScenario: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let region: TerminusTurnaroundRegion
    public let titleZh: String
    public let titleEn: String
    public let focus: TerminusTurnaroundFocus
    public let caseIDs: [String]

    public init(id: String, region: TerminusTurnaroundRegion, titleZh: String, titleEn: String,
                focus: TerminusTurnaroundFocus, caseIDs: [String]) {
        self.id = id
        self.region = region
        self.titleZh = titleZh
        self.titleEn = titleEn
        self.focus = focus
        self.caseIDs = caseIDs
    }
}

/// One worked case: an input and its exact output line.
public struct TerminusTurnaroundAuditCase: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let scenarioID: String
    public let input: TerminusTurnaroundInput
    public let expectedLine: String

    public init(id: String, scenarioID: String, input: TerminusTurnaroundInput, expectedLine: String) {
        self.id = id
        self.scenarioID = scenarioID
        self.input = input
        self.expectedLine = expectedLine
    }
}

/// The registry: constants, situations and worked cases.
public enum TerminusTurnaroundCrewSpec {
    // MARK: Constants for every class

    /// A driver's walking pace on the platform, in thousandths of a metre
    /// per second (1.25 m/s).
    public static let crewWalkSpeedPermilleMps = 1_250
    /// Locking the arriving cab, setting up the other and the brake test.
    public static let cabLockSetupSec = 60
    /// A driver already at the other end taking the train over.
    public static let relayHandoffSec = 30
    /// The latest arrival for which the minor part of the cleaning may be
    /// left out; a later train is handled by rule 3 rather than dirty.
    public static let cleaningSkipDelayCapSec = 900
    /// Driving the emptied train forward into a pocket siding.
    public static let pocketShuntSec = 180
    /// A reserve set leaving the depot and ready at the platform.
    public static let reserveEntrySec = 420
    /// The shortest reserve, as a share of the formation it replaces.
    public static let minReserveFormationPermille = 500
    public static let permilleScale = 1_000

    // MARK: Constants by class

    public static let urbanCommuterCarLengthM = 20
    public static let urbanCommuterDeboardClearanceSec = 30
    public static let urbanCommuterCabinFullSec = 60
    public static let urbanCommuterCabinMinorSec = 0
    public static let urbanCommuterMaxContinuousDutySec = 10_800

    public static let traLocalCarLengthM = 20
    public static let traLocalDeboardClearanceSec = 60
    public static let traLocalCabinFullSec = 180
    public static let traLocalCabinMinorSec = 60
    public static let traLocalMaxContinuousDutySec = 14_400

    public static let traReservedCarLengthM = 20
    public static let traReservedDeboardClearanceSec = 120
    public static let traReservedCabinFullSec = 900
    public static let traReservedCabinMinorSec = 300
    public static let traReservedMaxContinuousDutySec = 14_400

    public static let limitedExpressCarLengthM = 21
    public static let limitedExpressDeboardClearanceSec = 90
    public static let limitedExpressCabinFullSec = 420
    public static let limitedExpressCabinMinorSec = 120
    public static let limitedExpressMaxContinuousDutySec = 14_400

    /// One class's values.
    public static func profile(for stockClass: TerminusTurnaroundStockClass) -> TerminusTurnaroundStockProfile {
        switch stockClass {
        case .urbanCommuter:
            .init(stockClass: stockClass, carLengthM: urbanCommuterCarLengthM,
                  deboardClearanceSec: urbanCommuterDeboardClearanceSec, cabinFullSec: urbanCommuterCabinFullSec,
                  cabinMinorSec: urbanCommuterCabinMinorSec, maxContinuousDutySec: urbanCommuterMaxContinuousDutySec)
        case .traLocal:
            .init(stockClass: stockClass, carLengthM: traLocalCarLengthM,
                  deboardClearanceSec: traLocalDeboardClearanceSec, cabinFullSec: traLocalCabinFullSec,
                  cabinMinorSec: traLocalCabinMinorSec, maxContinuousDutySec: traLocalMaxContinuousDutySec)
        case .traReserved:
            .init(stockClass: stockClass, carLengthM: traReservedCarLengthM,
                  deboardClearanceSec: traReservedDeboardClearanceSec, cabinFullSec: traReservedCabinFullSec,
                  cabinMinorSec: traReservedCabinMinorSec, maxContinuousDutySec: traReservedMaxContinuousDutySec)
        case .limitedExpress:
            .init(stockClass: stockClass, carLengthM: limitedExpressCarLengthM,
                  deboardClearanceSec: limitedExpressDeboardClearanceSec, cabinFullSec: limitedExpressCabinFullSec,
                  cabinMinorSec: limitedExpressCabinMinorSec, maxContinuousDutySec: limitedExpressMaxContinuousDutySec)
        }
    }

    /// Every constant, its unit and where it comes from.
    public static let constants: [TerminusTurnaroundConstant] = [
        .init(name: "crewWalkSpeedPermilleMps", value: crewWalkSpeedPermilleMps, unit: .permille, provenance: .gameDefault),
        .init(name: "cabLockSetupSec", value: cabLockSetupSec, unit: .s, provenance: .gameDefault),
        .init(name: "relayHandoffSec", value: relayHandoffSec, unit: .s, provenance: .gameDefault),
        .init(name: "cleaningSkipDelayCapSec", value: cleaningSkipDelayCapSec, unit: .s, provenance: .gameDefault),
        .init(name: "pocketShuntSec", value: pocketShuntSec, unit: .s, provenance: .gameDefault),
        .init(name: "reserveEntrySec", value: reserveEntrySec, unit: .s, provenance: .gameDefault),
        .init(name: "minReserveFormationPermille", value: minReserveFormationPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "permilleScale", value: permilleScale, unit: .permille, provenance: .exactMath),
        .init(name: "urbanCommuterCarLengthM", value: urbanCommuterCarLengthM, unit: .m, provenance: .gameDefault),
        .init(name: "urbanCommuterDeboardClearanceSec", value: urbanCommuterDeboardClearanceSec, unit: .s, provenance: .gameDefault),
        .init(name: "urbanCommuterCabinFullSec", value: urbanCommuterCabinFullSec, unit: .s, provenance: .gameDefault),
        .init(name: "urbanCommuterCabinMinorSec", value: urbanCommuterCabinMinorSec, unit: .s, provenance: .gameDefault),
        .init(name: "urbanCommuterMaxContinuousDutySec", value: urbanCommuterMaxContinuousDutySec, unit: .s, provenance: .gameDefault),
        .init(name: "traLocalCarLengthM", value: traLocalCarLengthM, unit: .m, provenance: .gameDefault),
        .init(name: "traLocalDeboardClearanceSec", value: traLocalDeboardClearanceSec, unit: .s, provenance: .gameDefault),
        .init(name: "traLocalCabinFullSec", value: traLocalCabinFullSec, unit: .s, provenance: .gameDefault),
        .init(name: "traLocalCabinMinorSec", value: traLocalCabinMinorSec, unit: .s, provenance: .gameDefault),
        .init(name: "traLocalMaxContinuousDutySec", value: traLocalMaxContinuousDutySec, unit: .s, provenance: .gameDefault),
        .init(name: "traReservedCarLengthM", value: traReservedCarLengthM, unit: .m, provenance: .gameDefault),
        .init(name: "traReservedDeboardClearanceSec", value: traReservedDeboardClearanceSec, unit: .s, provenance: .gameDefault),
        .init(name: "traReservedCabinFullSec", value: traReservedCabinFullSec, unit: .s, provenance: .gameDefault),
        .init(name: "traReservedCabinMinorSec", value: traReservedCabinMinorSec, unit: .s, provenance: .gameDefault),
        .init(name: "traReservedMaxContinuousDutySec", value: traReservedMaxContinuousDutySec, unit: .s, provenance: .gameDefault),
        .init(name: "limitedExpressCarLengthM", value: limitedExpressCarLengthM, unit: .m, provenance: .gameDefault),
        .init(name: "limitedExpressDeboardClearanceSec", value: limitedExpressDeboardClearanceSec, unit: .s, provenance: .gameDefault),
        .init(name: "limitedExpressCabinFullSec", value: limitedExpressCabinFullSec, unit: .s, provenance: .gameDefault),
        .init(name: "limitedExpressCabinMinorSec", value: limitedExpressCabinMinorSec, unit: .s, provenance: .gameDefault),
        .init(name: "limitedExpressMaxContinuousDutySec", value: limitedExpressMaxContinuousDutySec, unit: .s, provenance: .gameDefault),
    ]

    /// The constants still to be tuned against real operations.
    public static var pendingConstants: [TerminusTurnaroundConstant] {
        constants.filter { $0.provenance == .gameDefault }
    }

    // MARK: Assumptions

    /// Every assumption of the contract: the `gameDefault` values still to
    /// be tuned and the `exactMath` formulas that are not.
    public static let pendingAssumptions: [(key: String, classification: String, note: String)] = [
        (key: "trainLengthM", classification: "exactMath", note: "cars × carLengthM"),
        (key: "crewWalkSec", classification: "exactMath", note: "ceil(trainLengthM × 1000 / crewWalkSpeedPermilleMps)"),
        (key: "sameDriverEndChangeSec", classification: "exactMath", note: "crewWalkSec + cabLockSetupSec"),
        (key: "relaySavingSec", classification: "exactMath", note: "sameDriverEndChangeSec − relayHandoffSec"),
        (key: "requiredTurnaroundSec", classification: "exactMath", note: "deboardClearanceSec + max(endChangeSec, cabinTurnaroundSec)"),
        (key: "availableBufferSec", classification: "exactMath", note: "scheduledTurnaroundSec − arrivalDelaySec"),
        (key: "recoveredSec", classification: "exactMath", note: "required before the relay and the shortened clean − required after"),
        (key: "outboundDelaySec", classification: "exactMath", note: "max(0, requiredTurnaroundSec + faultHoldSec − availableBufferSec)"),
        (key: "reserveOutboundDelaySec", classification: "exactMath", note: "max(0, deboardClearanceSec + pocketShuntSec + reserveEntrySec − availableBufferSec)"),
        (key: "crewDutyCheck", classification: "exactMath", note: "crewOnDutySec + max(planned required, availableBufferSec) + returnRunSec > maxContinuousDutySec"),
        (key: "reserveFormationCheck", classification: "exactMath", note: "reserveCars × 1000 ≥ cars × minReserveFormationPermille"),
        (key: "permilleScale", classification: "exactMath", note: "a thousandth is a thousandth"),
        (key: "crewWalkSpeedPermilleMps", classification: "gameDefault", note: "1.25 m/s, an unhurried walk on a crowded platform"),
        (key: "cabLockSetupSec", classification: "gameDefault", note: "locking one cab, setting up the other, the brake test"),
        (key: "relayHandoffSec", classification: "gameDefault", note: "a driver already in the other cab taking over"),
        (key: "cleaningSkipDelayCapSec", classification: "gameDefault", note: "15 minutes; a later train goes to rule 3 instead of running dirty"),
        (key: "pocketShuntSec", classification: "gameDefault", note: "driving forward into the pocket at shunting speed"),
        (key: "reserveEntrySec", classification: "gameDefault", note: "a reserve from the depot next to the terminus"),
        (key: "minReserveFormationPermille", classification: "gameDefault", note: "a reserve half as long as the train it replaces"),
        (key: "urbanCommuterCarLengthM", classification: "gameDefault", note: "a 20 m commuter car (E235, Sm5 per car rounded)"),
        (key: "urbanCommuterDeboardClearanceSec", classification: "gameDefault", note: "wide doors, everyone leaves at once"),
        (key: "urbanCommuterCabinFullSec", classification: "gameDefault", note: "a walk-through for litter, no seats to turn"),
        (key: "urbanCommuterCabinMinorSec", classification: "gameDefault", note: "nothing left to skip"),
        (key: "urbanCommuterMaxContinuousDutySec", classification: "gameDefault", note: "3 h at the controls of a dense city line"),
        (key: "traLocalCarLengthM", classification: "gameDefault", note: "a 20 m EMU car"),
        (key: "traLocalDeboardClearanceSec", classification: "gameDefault", note: "luggage and slower passengers"),
        (key: "traLocalCabinFullSec", classification: "gameDefault", note: "a sweep and a litter round"),
        (key: "traLocalCabinMinorSec", classification: "gameDefault", note: "the sweep"),
        (key: "traLocalMaxContinuousDutySec", classification: "gameDefault", note: "4 h"),
        (key: "traReservedCarLengthM", classification: "gameDefault", note: "EMU3000 and TEMU2000 cars rounded to 20 m"),
        (key: "traReservedDeboardClearanceSec", classification: "gameDefault", note: "long-distance passengers with luggage"),
        (key: "traReservedCabinFullSec", classification: "gameDefault", note: "15 min: every seat turned, a full clean"),
        (key: "traReservedCabinMinorSec", classification: "gameDefault", note: "vacuuming and the headrest covers"),
        (key: "traReservedMaxContinuousDutySec", classification: "gameDefault", note: "4 h"),
        (key: "limitedExpressCarLengthM", classification: "gameDefault", note: "a 21 m limited-express car"),
        (key: "limitedExpressDeboardClearanceSec", classification: "gameDefault", note: "airport passengers with suitcases"),
        (key: "limitedExpressCabinFullSec", classification: "gameDefault", note: "the seven-minute team clean"),
        (key: "limitedExpressCabinMinorSec", classification: "gameDefault", note: "the wipe-down after the seats are turned"),
        (key: "limitedExpressMaxContinuousDutySec", classification: "gameDefault", note: "4 h"),
    ]

    // MARK: The twelve situations

    public static let standardScenarios: [TerminusTurnaroundScenario] = [
        .init(id: "S01", region: .tokyo, titleZh: "山手線大崎折返：雙端預接班交接", titleEn: "Yamanote Line at Osaki: a relay driver waits at the far end",
              focus: .turnaroundBreakdown, caseIDs: ["C01", "C02"]),
        .init(id: "S02", region: .tokyo, titleZh: "山手線池袋折返：誤點啟動待命司機接力換端", titleEn: "Yamanote Line at Ikebukuro: a standby driver relays a late train",
              focus: .delayCompression, caseIDs: ["C03", "C04"]),
        .init(id: "S03", region: .kansai, titleZh: "關西機場はるか七分鐘快清正點發車", titleEn: "Haruka at Kansai Airport: the seven-minute clean, away on time",
              focus: .turnaroundBreakdown, caseIDs: ["C05"]),
        .init(id: "S04", region: .kansai, titleZh: "關西機場はるか誤點省略次要整潔", titleEn: "A late Haruka at Kansai Airport: the minor cleaning left out",
              focus: .delayCompression, caseIDs: ["C06"]),
        .init(id: "S05", region: .taiwan, titleZh: "臺東站 EMU3000 誤點 14 分鐘佔股調入袋狀線", titleEn: "An EMU3000 fourteen minutes late at Taitung goes into the pocket siding",
              focus: .platformHold, caseIDs: ["C07", "C08"]),
        .init(id: "S06", region: .taiwan, titleZh: "內灣線內灣站單月台無袋狀線故障回送", titleEn: "A faulty train at single-platform Neiwan runs empty to the depot",
              focus: .platformHold, caseIDs: ["C09"]),
        .init(id: "S07", region: .helsinki, titleZh: "赫爾辛基中央車站尖峰減編預備替補", titleEn: "A shorter reserve set at Helsinki Central in the peak",
              focus: .platformHold, caseIDs: ["C10", "C11"]),
        .init(id: "S08", region: .taiwan, titleZh: "樹林站普悠瑪誤點 20 分鐘仍完整整備", titleEn: "A Puyuma twenty minutes late at Shulin still gets its full clean",
              focus: .delayCompression, caseIDs: ["C12"]),
        .init(id: "S09", region: .taiwan, titleZh: "台北捷運淡水站司機執勤上限叫接班", titleEn: "A Taipei Metro driver at Tamsui reaches the duty limit; a relief is called",
              focus: .crewDuty, caseIDs: ["C13"]),
        .init(id: "S10", region: .tokyo, titleZh: "新宿站特急執勤上限待命司機接班", titleEn: "A limited-express driver at Shinjuku is relieved by the standby driver",
              focus: .crewDuty, caseIDs: ["C14"]),
        .init(id: "S11", region: .taiwan, titleZh: "非法負編組長度拒絕", titleEn: "A negative formation length is refused",
              focus: .inputValidation, caseIDs: ["C15"]),
        .init(id: "S12", region: .taiwan, titleZh: "無月台終點拒絕", titleEn: "A terminus with no platform is refused",
              focus: .inputValidation, caseIDs: ["C16"]),
    ]

    // MARK: The sixteen worked cases

    public static let standardAuditCases: [TerminusTurnaroundAuditCase] = [
        .init(
            id: "C01", scenarioID: "S01",
            input: .init(stockClass: .urbanCommuter, cars: 11, platformLengthM: 230, scheduledTurnaroundSec: 240,
                         arrivalDelaySec: 0, endChangePlan: .rosteredRelay, standbyRelayCrew: 0, crewOnDutySec: 7_200,
                         returnRunSec: 3_600, reliefCrewEtaSec: nil, faultHoldSec: 0, platformHoldLimitSec: 600,
                         pocketSidingFree: true, reserveCars: 0),
            expectedLine: "C01 status=onTime action=turnbackInPlace length=220 deboard=30 endChange=30 cabin=60 required=90 buffer=240 recovered=0 outbound=0 hold=240 flags=-"
        ),
        .init(
            id: "C02", scenarioID: "S01",
            input: .init(stockClass: .urbanCommuter, cars: 11, platformLengthM: 230, scheduledTurnaroundSec: 240,
                         arrivalDelaySec: 200, endChangePlan: .rosteredRelay, standbyRelayCrew: 0, crewOnDutySec: 7_200,
                         returnRunSec: 3_600, reliefCrewEtaSec: nil, faultHoldSec: 0, platformHoldLimitSec: 600,
                         pocketSidingFree: true, reserveCars: 0),
            expectedLine: "C02 status=delayedOutbound action=turnbackInPlace length=220 deboard=30 endChange=30 cabin=60 required=90 buffer=40 recovered=0 outbound=50 hold=90 flags=-"
        ),
        .init(
            id: "C03", scenarioID: "S02",
            input: .init(stockClass: .urbanCommuter, cars: 11, platformLengthM: 230, scheduledTurnaroundSec: 360,
                         arrivalDelaySec: 150, endChangePlan: .sameDriverWalk, standbyRelayCrew: 1, crewOnDutySec: 5_400,
                         returnRunSec: 3_600, reliefCrewEtaSec: nil, faultHoldSec: 0, platformHoldLimitSec: 600,
                         pocketSidingFree: false, reserveCars: 0),
            expectedLine: "C03 status=recovered action=turnbackInPlace length=220 deboard=30 endChange=30 cabin=60 required=90 buffer=210 recovered=176 outbound=0 hold=210 flags=crewRelaySwap"
        ),
        .init(
            id: "C04", scenarioID: "S02",
            input: .init(stockClass: .urbanCommuter, cars: 11, platformLengthM: 230, scheduledTurnaroundSec: 360,
                         arrivalDelaySec: 150, endChangePlan: .sameDriverWalk, standbyRelayCrew: 0, crewOnDutySec: 5_400,
                         returnRunSec: 3_600, reliefCrewEtaSec: nil, faultHoldSec: 0, platformHoldLimitSec: 600,
                         pocketSidingFree: false, reserveCars: 0),
            expectedLine: "C04 status=delayedOutbound action=turnbackInPlace length=220 deboard=30 endChange=236 cabin=60 required=266 buffer=210 recovered=0 outbound=56 hold=266 flags=-"
        ),
        .init(
            id: "C05", scenarioID: "S03",
            input: .init(stockClass: .limitedExpress, cars: 9, platformLengthM: 200, scheduledTurnaroundSec: 540,
                         arrivalDelaySec: 0, endChangePlan: .sameDriverWalk, standbyRelayCrew: 0, crewOnDutySec: 4_200,
                         returnRunSec: 4_500, reliefCrewEtaSec: nil, faultHoldSec: 0, platformHoldLimitSec: 1_200,
                         pocketSidingFree: false, reserveCars: 0),
            expectedLine: "C05 status=onTime action=turnbackInPlace length=189 deboard=90 endChange=212 cabin=420 required=510 buffer=540 recovered=0 outbound=0 hold=540 flags=-"
        ),
        .init(
            id: "C06", scenarioID: "S04",
            input: .init(stockClass: .limitedExpress, cars: 9, platformLengthM: 200, scheduledTurnaroundSec: 540,
                         arrivalDelaySec: 240, endChangePlan: .sameDriverWalk, standbyRelayCrew: 0, crewOnDutySec: 4_200,
                         returnRunSec: 4_500, reliefCrewEtaSec: nil, faultHoldSec: 0, platformHoldLimitSec: 1_200,
                         pocketSidingFree: false, reserveCars: 0),
            expectedLine: "C06 status=delayedOutbound action=turnbackInPlace length=189 deboard=90 endChange=212 cabin=300 required=390 buffer=300 recovered=120 outbound=90 hold=390 flags=minorCleaningSkipped"
        ),
        .init(
            id: "C07", scenarioID: "S05",
            input: .init(stockClass: .traReserved, cars: 12, platformLengthM: 260, scheduledTurnaroundSec: 1_800,
                         arrivalDelaySec: 840, endChangePlan: .rosteredRelay, standbyRelayCrew: 0, crewOnDutySec: 0,
                         returnRunSec: 13_200, reliefCrewEtaSec: nil, faultHoldSec: 900, platformHoldLimitSec: 1_500,
                         pocketSidingFree: true, reserveCars: 12),
            expectedLine: "C07 status=reserveSubstituted action=shuntToPocketAndDispatchReserve length=240 deboard=120 endChange=30 cabin=840 required=960 buffer=960 recovered=60 outbound=0 hold=300 flags=minorCleaningSkipped,faultHold,holdLimitExceeded,shuntedToPocket"
        ),
        .init(
            id: "C08", scenarioID: "S05",
            input: .init(stockClass: .traReserved, cars: 12, platformLengthM: 260, scheduledTurnaroundSec: 1_800,
                         arrivalDelaySec: 840, endChangePlan: .rosteredRelay, standbyRelayCrew: 0, crewOnDutySec: 0,
                         returnRunSec: 13_200, reliefCrewEtaSec: nil, faultHoldSec: 900, platformHoldLimitSec: 1_500,
                         pocketSidingFree: true, reserveCars: 0),
            expectedLine: "C08 status=returnRunCancelled action=cancelReturnRunWithNotice length=240 deboard=120 endChange=30 cabin=840 required=960 buffer=960 recovered=60 outbound=0 hold=300 flags=minorCleaningSkipped,faultHold,holdLimitExceeded,shuntedToPocket"
        ),
        .init(
            id: "C09", scenarioID: "S06",
            input: .init(stockClass: .traLocal, cars: 3, platformLengthM: 80, scheduledTurnaroundSec: 900,
                         arrivalDelaySec: 0, endChangePlan: .sameDriverWalk, standbyRelayCrew: 0, crewOnDutySec: 3_600,
                         returnRunSec: 2_400, reliefCrewEtaSec: nil, faultHoldSec: 1_800, platformHoldLimitSec: 1_200,
                         pocketSidingFree: false, reserveCars: 0),
            expectedLine: "C09 status=returnRunCancelled action=cancelReturnRunWithNotice length=60 deboard=60 endChange=108 cabin=180 required=240 buffer=900 recovered=0 outbound=0 hold=168 flags=faultHold,holdLimitExceeded,deadheadToDepot"
        ),
        .init(
            id: "C10", scenarioID: "S07",
            input: .init(stockClass: .urbanCommuter, cars: 8, platformLengthM: 220, scheduledTurnaroundSec: 420,
                         arrivalDelaySec: 0, endChangePlan: .sameDriverWalk, standbyRelayCrew: 0, crewOnDutySec: 3_600,
                         returnRunSec: 2_700, reliefCrewEtaSec: nil, faultHoldSec: 1_800, platformHoldLimitSec: 900,
                         pocketSidingFree: true, reserveCars: 4),
            expectedLine: "C10 status=reserveSubstituted action=shuntToPocketAndDispatchReserve length=160 deboard=30 endChange=188 cabin=60 required=218 buffer=420 recovered=0 outbound=210 hold=210 flags=faultHold,holdLimitExceeded,shuntedToPocket,reducedFormation"
        ),
        .init(
            id: "C11", scenarioID: "S07",
            input: .init(stockClass: .urbanCommuter, cars: 8, platformLengthM: 220, scheduledTurnaroundSec: 420,
                         arrivalDelaySec: 0, endChangePlan: .sameDriverWalk, standbyRelayCrew: 0, crewOnDutySec: 3_600,
                         returnRunSec: 2_700, reliefCrewEtaSec: nil, faultHoldSec: 1_800, platformHoldLimitSec: 900,
                         pocketSidingFree: true, reserveCars: 3),
            expectedLine: "C11 status=returnRunCancelled action=cancelReturnRunWithNotice length=160 deboard=30 endChange=188 cabin=60 required=218 buffer=420 recovered=0 outbound=0 hold=210 flags=faultHold,holdLimitExceeded,shuntedToPocket,reserveTooShort"
        ),
        .init(
            id: "C12", scenarioID: "S08",
            input: .init(stockClass: .traReserved, cars: 8, platformLengthM: 200, scheduledTurnaroundSec: 1_500,
                         arrivalDelaySec: 1_200, endChangePlan: .sameDriverWalk, standbyRelayCrew: 0, crewOnDutySec: 3_000,
                         returnRunSec: 7_800, reliefCrewEtaSec: nil, faultHoldSec: 0, platformHoldLimitSec: 1_800,
                         pocketSidingFree: true, reserveCars: 0),
            expectedLine: "C12 status=delayedOutbound action=turnbackInPlace length=160 deboard=120 endChange=188 cabin=900 required=1020 buffer=300 recovered=0 outbound=720 hold=1020 flags=cleaningSkipCapExceeded"
        ),
        .init(
            id: "C13", scenarioID: "S09",
            input: .init(stockClass: .urbanCommuter, cars: 6, platformLengthM: 140, scheduledTurnaroundSec: 240,
                         arrivalDelaySec: 0, endChangePlan: .sameDriverWalk, standbyRelayCrew: 0, crewOnDutySec: 9_000,
                         returnRunSec: 2_400, reliefCrewEtaSec: 300, faultHoldSec: 0, platformHoldLimitSec: 600,
                         pocketSidingFree: false, reserveCars: 0),
            expectedLine: "C13 status=delayedOutbound action=turnbackInPlace length=120 deboard=30 endChange=330 cabin=60 required=360 buffer=240 recovered=0 outbound=120 hold=360 flags=crewDutyLimit,reliefCrewCalled"
        ),
        .init(
            id: "C14", scenarioID: "S10",
            input: .init(stockClass: .limitedExpress, cars: 12, platformLengthM: 260, scheduledTurnaroundSec: 600,
                         arrivalDelaySec: 0, endChangePlan: .sameDriverWalk, standbyRelayCrew: 1, crewOnDutySec: 6_000,
                         returnRunSec: 9_000, reliefCrewEtaSec: nil, faultHoldSec: 0, platformHoldLimitSec: 900,
                         pocketSidingFree: true, reserveCars: 0),
            expectedLine: "C14 status=onTime action=turnbackInPlace length=252 deboard=90 endChange=30 cabin=420 required=510 buffer=600 recovered=0 outbound=0 hold=600 flags=crewDutyLimit,crewReliefAssigned"
        ),
        .init(
            id: "C15", scenarioID: "S11",
            input: .init(stockClass: .traLocal, cars: -2, platformLengthM: 200, scheduledTurnaroundSec: 600,
                         arrivalDelaySec: 0, endChangePlan: .sameDriverWalk, standbyRelayCrew: 0, crewOnDutySec: 0,
                         returnRunSec: 1_800, reliefCrewEtaSec: nil, faultHoldSec: 0, platformHoldLimitSec: 900,
                         pocketSidingFree: false, reserveCars: 0),
            expectedLine: "C15 status=rejected action=- length=0 deboard=0 endChange=0 cabin=0 required=0 buffer=0 recovered=0 outbound=0 hold=0 flags=invalidCars"
        ),
        .init(
            id: "C16", scenarioID: "S12",
            input: .init(stockClass: .traLocal, cars: 4, platformLengthM: 0, scheduledTurnaroundSec: 600,
                         arrivalDelaySec: 0, endChangePlan: .sameDriverWalk, standbyRelayCrew: 0, crewOnDutySec: 0,
                         returnRunSec: 1_800, reliefCrewEtaSec: nil, faultHoldSec: 0, platformHoldLimitSec: 900,
                         pocketSidingFree: false, reserveCars: 0),
            expectedLine: "C16 status=rejected action=- length=0 deboard=0 endChange=0 cabin=0 required=0 buffer=0 recovered=0 outbound=0 hold=0 flags=noPlatform"
        ),
    ]

    /// What is wrong with the registry; empty when it holds together.
    public static func problems() -> [String] {
        var found: [String] = []
        if permilleScale != 1_000 { found.append("permilleScale is not 1000") }
        if crewWalkSpeedPermilleMps <= 0 { found.append("crewWalkSpeedPermilleMps is not positive") }
        if !(relayHandoffSec < cabLockSetupSec) { found.append("a relay handoff is not quicker than locking and setting up a cab") }
        if !(minReserveFormationPermille > 0 && minReserveFormationPermille <= permilleScale) {
            found.append("minReserveFormationPermille is outside 1 ... 1000")
        }
        for stockClass in TerminusTurnaroundStockClass.allCases {
            let p = profile(for: stockClass)
            if p.carLengthM <= 0 { found.append("\(stockClass.rawValue) car length is not positive") }
            if !(0 ... p.cabinFullSec).contains(p.cabinMinorSec) {
                found.append("\(stockClass.rawValue) minor cleaning is outside 0 ... the full clean")
            }
            if p.deboardClearanceSec <= 0 || p.maxContinuousDutySec <= 0 {
                found.append("\(stockClass.rawValue) clearance or duty is not positive")
            }
        }
        var names = Set<String>()
        for constant in constants where !names.insert(constant.name).inserted {
            found.append("constant \(constant.name) listed twice")
        }
        let gameDefaults = Set(pendingConstants.map(\.name))
        let pendingGameDefaults = Set(pendingAssumptions.filter { $0.classification == "gameDefault" }.map(\.key))
        if gameDefaults != pendingGameDefaults { found.append("pendingAssumptions do not list exactly the gameDefault constants") }
        for item in pendingAssumptions where item.classification != "gameDefault" && item.classification != "exactMath" {
            found.append("assumption \(item.key) is classified \(item.classification)")
        }
        if Set(pendingAssumptions.map(\.key)).count != pendingAssumptions.count { found.append("an assumption is listed twice") }
        if standardScenarios.count != 12 { found.append("\(standardScenarios.count) scenarios, not 12") }
        if standardAuditCases.count != 16 { found.append("\(standardAuditCases.count) cases, not 16") }
        if Set(standardScenarios.map(\.id)).count != standardScenarios.count { found.append("duplicate scenario id") }
        if Set(standardAuditCases.map(\.id)).count != standardAuditCases.count { found.append("duplicate case id") }
        if Set(standardScenarios.map(\.region)) != Set(TerminusTurnaroundRegion.allCases) { found.append("a region has no scenario") }
        if Set(standardScenarios.map(\.focus)) != Set(TerminusTurnaroundFocus.allCases) { found.append("a rule has no scenario") }
        for (index, item) in standardAuditCases.enumerated() {
            let id = "C" + (index + 1 < 10 ? "0" : "") + String(index + 1)
            if item.id != id { found.append("case \(index + 1) is \(item.id), not \(id)") }
            if !item.expectedLine.hasPrefix(item.id + " ") { found.append("\(item.id) line does not start with its id") }
            guard let scenario = standardScenarios.first(where: { $0.id == item.scenarioID }) else {
                found.append("\(item.id) names unknown scenario \(item.scenarioID)")
                continue
            }
            if !scenario.caseIDs.contains(item.id) { found.append("\(scenario.id) does not list \(item.id)") }
        }
        for scenario in standardScenarios {
            if scenario.caseIDs.isEmpty { found.append("\(scenario.id) has no case") }
            for caseID in scenario.caseIDs
            where !standardAuditCases.contains(where: { $0.id == caseID && $0.scenarioID == scenario.id }) {
                found.append("\(scenario.id) lists \(caseID), which is not its case")
            }
        }
        return found
    }
}

// TRA-CARRIAGE-DOOR-PLATFORM-MAPPING-SPEC (decision 1529): the engine.
//
// `TraPlatformFitChecker` lays a formation along a platform and answers
// whether every door opens, whether only the middle cars open (selective
// door operation) or whether the train must not stop there, and where the
// accessible door and the 騰雲座艙 car land. `TraBoardingCrowdModel` spreads
// the boarding and alighting passengers over the open doors, with and
// without the platform car guide, and finds the slowest door.
// `TraDoorStandardCaseRunner` formats the sixteen standard cases exactly as
// the registry, decision 1529 and the audit tool hold them.
//
// Whole numbers only: centimetres, doors, passengers (in nano-passengers
// while they are being shared out), seconds and permille. Every division of
// a value that can be negative is a floor division, as Python's `//` is.

import Foundation

/// What a stop at a platform allows.
public enum TraStopVerdict: String, Sendable, Equatable, Codable, CaseIterable {
    /// The whole train fits: every passenger door opens on the platform.
    case allDoorsOpen
    /// The train is longer than the platform but overhangs at most one
    /// vehicle at each end: only the cars whose doors are all on the
    /// platform open, the others stay shut and passengers are told to move
    /// to the middle cars.
    case selectiveDoorOperation
    /// The train must not be scheduled to stop here.
    case rejected
}

/// Why a stop is rejected.
enum TraRejectReason: String, Sendable, Equatable, Codable, CaseIterable {
    /// More than one vehicle overhangs an end of the platform.
    case overhang
    /// The accessible (無障礙／親子推車) car would stand off the platform.
    case accessibleOff
}

/// Where the accessible door stands.
enum TraAccessibleDoorState: String, Sendable, Equatable, Codable, CaseIterable {
    /// Wholly inside the platform's ramp zone.
    case ramp
    /// On the platform, outside the ramp zone.
    case level
    /// Its car does not open on the platform.
    case off
}

/// Whether the 騰雲座艙 car opens.
enum TraBusinessCarState: String, Sendable, Equatable, Codable, CaseIterable {
    case on
    case off
}

/// What a platform car guide sign marks.
enum TraGuideSignKind: String, Sendable, Equatable, Codable, CaseIterable {
    case regular
    case business
    case accessible
}

/// One vehicle laid along the platform, cm from the platform's front end.
struct TraPlacedCar: Sendable, Equatable, Codable {
    /// From 1, locomotives included.
    let number: Int
    let typeID: String
    let startCm: Int
    let endCm: Int
    let doorCentresCm: [Int]
    let doorWidthCm: Int
    let isLocomotive: Bool

    var centreCm: Int { TraPlatformFitChecker.floorDiv(startCm + endCm, 2) }
    var hasPassengerDoors: Bool { !doorCentresCm.isEmpty }
}

/// A platform car guide sign (月台車廂引導牌): a queue mark at one open door.
struct TraPlatformGuideSign: Sendable, Equatable, Codable {
    let car: Int
    let doorIndex: Int
    let positionCm: Int
    let kind: TraGuideSignKind
}

/// The answer of a stop.
public struct TraStopResult: Sendable, Equatable, Codable {
    public let formation: TraFormationID
    let platformLengthCm: Int
    /// Where car 1's front stands, cm from the platform's front end.
    let headCm: Int
    let cars: [TraPlacedCar]
    public let verdict: TraStopVerdict
    let reasons: [TraRejectReason]
    /// The cars whose doors open, by number; empty when rejected.
    public let openCars: [Int]
    /// Vehicles with passenger doors.
    public let passengerCars: Int
    let openDoors: Int
    let totalDoors: Int
    /// Passenger cars kept shut under selective door operation.
    public let lockedCars: [Int]
    let frontOverhangCm: Int
    let rearOverhangCm: Int
    let accessibleCar: Int
    let accessibleState: TraAccessibleDoorState
    let accessibleDoorCentreCm: Int
    /// Distance from the accessible door to the nearest elevator, nil when
    /// the platform has none.
    let elevatorGapCm: Int?
    /// 0 when the formation has no business car.
    let businessCar: Int
    let businessState: TraBusinessCarState?

    /// The standard cases' exact text.
    var formatted: String {
        let verdictText: String
        let closedText: String
        switch verdict {
        case .rejected:
            verdictText = "rejected(" + reasons.map(\.rawValue).joined(separator: ",") + ")"
            closedText = "all"
        case .allDoorsOpen, .selectiveDoorOperation:
            verdictText = verdict.rawValue
            closedText = lockedCars.isEmpty ? "-" : lockedCars.map(String.init).joined(separator: ",")
        }
        let gapText = elevatorGapCm.map(String.init) ?? "-"
        let businessText = businessState.map { "\(businessCar):\($0.rawValue)" } ?? "-"
        return "\(verdictText) vehicles=\(cars.count) openCars=\(openCars.count)/\(passengerCars) "
            + "doors=\(openDoors)/\(totalDoors) closed=\(closedText) "
            + "overhang=\(frontOverhangCm)/\(rearOverhangCm) accessible=\(accessibleCar):\(accessibleState.rawValue) "
            + "gap=\(gapText) business=\(businessText)"
    }
}

/// Lays a formation along a platform and checks the stop.
enum TraPlatformFitChecker {
    private typealias Registry = TraCarriageDoorPlatformRegistry

    static let formulaVersion = "tra-carriage-door-platform-v1"

    /// Floor division for a positive divisor, as Python's `//`.
    static func floorDiv(_ value: Int, _ divisor: Int) -> Int {
        let quotient = value / divisor
        return (value % divisor != 0 && value < 0) ? quotient - 1 : quotient
    }

    /// Ceiling division of a non-negative value by a positive divisor.
    static func ceilDiv(_ value: Int, _ divisor: Int) -> Int {
        -floorDiv(-value, divisor)
    }

    /// Whether a door of `width` centred at `centre` lies wholly in
    /// `[low, high]` (flush counts).
    static func doorWithin(centre: Int, width: Int, low: Int, high: Int) -> Bool {
        let half = width / 2
        return centre - half >= low && centre + half <= high
    }

    /// The formation's length over couplers, cm.
    static func length(of formation: TraFormation) -> Int {
        formation.cars.reduce(0) { $0 + (Registry.carType(id: $1)?.lengthCm ?? 0) }
    }

    /// The vehicles laid from `head`, car 1 first.
    static func layout(_ formation: TraFormation, head: Int) -> [TraPlacedCar] {
        var cars: [TraPlacedCar] = []
        var position = head
        for (index, typeID) in formation.cars.enumerated() {
            guard let type = Registry.carType(id: typeID) else { continue }
            let start = position
            position += type.lengthCm
            cars.append(TraPlacedCar(
                number: index + 1, typeID: typeID, startCm: start, endCm: position,
                doorCentresCm: type.doorOffsetsCm.map { start + $0 }, doorWidthCm: type.doorWidthCm,
                isLocomotive: type.isLocomotive))
        }
        return cars
    }

    /// The front's position for a policy: centred is ⌊(platform − train) / 2⌋.
    static func head(for formation: TraFormation, platformLengthCm: Int, policy: TraStopPolicy, headCm: Int) -> Int {
        switch policy {
        case .centered: return floorDiv(platformLengthCm - length(of: formation), 2)
        case .headAt: return headCm
        }
    }

    static func check(
        formation: TraFormation, platform: TraPlatform, platformLengthCm: Int? = nil,
        policy: TraStopPolicy, headCm: Int = 0
    ) -> TraStopResult {
        let platformLength = platformLengthCm ?? platform.effectiveLengthCm
        let total = length(of: formation)
        let head = head(for: formation, platformLengthCm: platformLength, policy: policy, headCm: headCm)
        let cars = layout(formation, head: head)
        let front = max(0, -head)
        let rear = max(0, head + total - platformLength)
        let limit = Registry.maxOverhangVehicles
        let firstLength = cars.prefix(limit).reduce(0) { $0 + ($1.endCm - $1.startCm) }
        let lastLength = cars.suffix(limit).reduce(0) { $0 + ($1.endCm - $1.startCm) }
        let passenger = cars.filter(\.hasPassengerDoors)
        let onPlatform = passenger.filter { car in
            car.doorCentresCm.allSatisfy {
                doorWithin(centre: $0, width: car.doorWidthCm, low: 0, high: platformLength)
            }
        }.map(\.number)

        let accessible = cars[formation.accessibleCar - 1]
        let accessibleDoor = accessible.doorCentresCm[formation.accessibleDoorIndex]
        let accessibleState: TraAccessibleDoorState
        if !onPlatform.contains(accessible.number) {
            accessibleState = .off
        } else if doorWithin(
            centre: accessibleDoor, width: accessible.doorWidthCm, low: platform.rampStartCm, high: platform.rampEndCm) {
            accessibleState = .ramp
        } else {
            accessibleState = .level
        }
        let elevators = platform.accessPoints.filter { $0.kind == .elevator }.map(\.positionCm)
        let gap = elevators.map { abs(accessibleDoor - $0) }.min()

        var reasons: [TraRejectReason] = []
        if front > firstLength || rear > lastLength { reasons.append(.overhang) }
        if accessibleState == .off { reasons.append(.accessibleOff) }

        let business = formation.businessCar
        let businessState: TraBusinessCarState? = business == 0
            ? nil : (onPlatform.contains(business) && reasons.isEmpty ? .on : .off)
        let totalDoors = passenger.reduce(0) { $0 + $1.doorCentresCm.count }

        let verdict: TraStopVerdict
        let openCars: [Int]
        let locked: [Int]
        if !reasons.isEmpty {
            verdict = .rejected
            openCars = []
            locked = passenger.map(\.number)
        } else {
            openCars = onPlatform
            locked = passenger.map(\.number).filter { !onPlatform.contains($0) }
            verdict = locked.isEmpty ? .allDoorsOpen : .selectiveDoorOperation
        }
        let openDoors = passenger.filter { openCars.contains($0.number) }.reduce(0) { $0 + $1.doorCentresCm.count }
        return TraStopResult(
            formation: formation.id, platformLengthCm: platformLength, headCm: head, cars: cars, verdict: verdict,
            reasons: reasons, openCars: openCars, passengerCars: passenger.count, openDoors: openDoors,
            totalDoors: totalDoors, lockedCars: locked, frontOverhangCm: front, rearOverhangCm: rear,
            accessibleCar: formation.accessibleCar, accessibleState: accessibleState,
            accessibleDoorCentreCm: accessibleDoor, elevatorGapCm: gap, businessCar: business,
            businessState: businessState)
    }

    /// The car guide signs of a stop: one queue mark at each open door, a
    /// locomotive never has one.
    static func guideSigns(for result: TraStopResult, formation: TraFormation) -> [TraPlatformGuideSign] {
        var signs: [TraPlatformGuideSign] = []
        for car in result.cars where result.openCars.contains(car.number) {
            for (index, centre) in car.doorCentresCm.enumerated() {
                let kind: TraGuideSignKind
                if car.number == formation.businessCar {
                    kind = .business
                } else if car.number == formation.accessibleCar && index == formation.accessibleDoorIndex {
                    kind = .accessible
                } else {
                    kind = .regular
                }
                signs.append(TraPlatformGuideSign(car: car.number, doorIndex: index, positionCm: centre, kind: kind))
            }
        }
        return signs
    }
}

/// One open door's share of a stop's passengers.
struct TraDoorLoad: Sendable, Equatable, Codable {
    let car: Int
    let centreCm: Int
    let widthCm: Int
    /// Boarding and alighting passengers, in nano-passengers (`loadScale`).
    let loadNano: Int
    let seconds: Int
}

/// Every open door's load for one crowd concentration.
struct TraCrowdPass: Sendable, Equatable, Codable {
    let concentrationPermille: Int
    let doors: [TraDoorLoad]
    let bottleneckSec: Int
    /// The first car, front to back, holding the slowest door.
    let bottleneckCar: Int
    let dwellSec: Int
    /// Slowest door's load over the mean door load, permille.
    let overloadPermille: Int
}

/// A crowd scenario: the stop, then the passes without and with the guide.
struct TraCrowdResult: Sendable, Equatable, Codable {
    let stop: TraStopResult
    let unguided: TraCrowdPass?
    let guided: TraCrowdPass?
    let savedSec: Int
    let improvementPermille: Int

    var formatted: String {
        guard let plain = unguided, let guide = guided else {
            return "crowd rejected(" + stop.reasons.map(\.rawValue).joined(separator: ",") + ")"
        }
        return "crowd doors=\(plain.doors.count) unguided=\(plain.bottleneckSec)s@car\(plain.bottleneckCar) "
            + "guided=\(guide.bottleneckSec)s@car\(guide.bottleneckCar) dwell=\(plain.dwellSec)/\(guide.dwellSec) "
            + "saved=\(savedSec)s improve=\(improvementPermille)‰ overload=\(plain.overloadPermille)/\(guide.overloadPermille)‰"
    }
}

/// Spreads passengers over the open doors. Each access point's regular
/// passengers go `concentration` permille to the doors of the
/// `nearCarsPerAccess` open cars nearest it and the rest evenly to every
/// regular door; the 騰雲座艙 share boards only the business car's doors;
/// alighting passengers leave evenly from every open door.
enum TraBoardingCrowdModel {
    private typealias Registry = TraCarriageDoorPlatformRegistry

    static func pass(
        formation: TraFormation, platform: TraPlatform, stop: TraStopResult,
        boarding: Int, alighting: Int, concentration: Int
    ) -> TraCrowdPass {
        let per = Registry.permilleDenominator
        let scale = Registry.loadScale
        let openCars = stop.cars.filter { stop.openCars.contains($0.number) }
        let business = formation.businessCar
        var doors: [(car: Int, centre: Int, width: Int)] = []
        for car in openCars {
            for centre in car.doorCentresCm { doors.append((car.number, centre, car.doorWidthCm)) }
        }
        let businessDoors = doors.indices.filter { doors[$0].car == business }
        let regularDoors = doors.indices.filter { doors[$0].car != business }
        let regularCars = openCars.filter { $0.number != business }
        let share = businessDoors.isEmpty ? 0 : Registry.businessSharePermille
        var loads = Array(repeating: 0, count: doors.count)
        let pool = boarding * (per - share)
        for access in platform.accessPoints {
            let base = pool * access.sharePermille
            let near = regularCars.sorted {
                let first = abs($0.centreCm - access.positionCm)
                let second = abs($1.centreCm - access.positionCm)
                return first != second ? first < second : $0.number < $1.number
            }
            let nearNumbers = Set(near.prefix(Registry.nearCarsPerAccess).map(\.number))
            let nearDoors = regularDoors.filter { nearNumbers.contains(doors[$0].car) }
            for index in nearDoors {
                loads[index] += base * concentration / nearDoors.count
            }
            for index in regularDoors {
                loads[index] += base * (per - concentration) / regularDoors.count
            }
        }
        for index in businessDoors {
            loads[index] += boarding * share * (scale / per) / businessDoors.count
        }
        for index in doors.indices {
            loads[index] += alighting * scale / doors.count
        }
        let entries = doors.indices.map { index in
            TraDoorLoad(
                car: doors[index].car, centreCm: doors[index].centre, widthCm: doors[index].width,
                loadNano: loads[index], seconds: seconds(width: doors[index].width, load: loads[index]))
        }
        let worst = entries.map(\.seconds).max() ?? 0
        let car = entries.first { $0.seconds == worst }?.car ?? 0
        let total = loads.reduce(0, +)
        let overload = total > 0 ? (loads.max() ?? 0) * doors.count * per / total : 0
        return TraCrowdPass(
            concentrationPermille: concentration, doors: entries, bottleneckSec: worst, bottleneckCar: car,
            dwellSec: max(Registry.minimumDwellSec, worst + Registry.doorCycleSec), overloadPermille: overload)
    }

    /// Seconds one door needs for `load` nano-passengers, rounded up.
    static func seconds(width: Int, load: Int) -> Int {
        let flow = width >= Registry.wideDoorMinimumWidthCm
            ? Registry.wideDoorFlowPerMinute : Registry.narrowDoorFlowPerMinute
        return TraPlatformFitChecker.ceilDiv(load * Registry.secondsPerMinute, flow * Registry.loadScale)
    }

    static func evaluate(
        formation: TraFormation, platform: TraPlatform, stop: TraStopResult, boarding: Int, alighting: Int
    ) -> TraCrowdResult {
        guard stop.verdict != .rejected else {
            return TraCrowdResult(stop: stop, unguided: nil, guided: nil, savedSec: 0, improvementPermille: 0)
        }
        let plain = pass(
            formation: formation, platform: platform, stop: stop, boarding: boarding, alighting: alighting,
            concentration: Registry.unguidedConcentrationPermille)
        let guide = pass(
            formation: formation, platform: platform, stop: stop, boarding: boarding, alighting: alighting,
            concentration: Registry.guidedConcentrationPermille)
        let improvement = plain.bottleneckSec > 0
            ? (plain.bottleneckSec - guide.bottleneckSec) * Registry.permilleDenominator / plain.bottleneckSec : 0
        return TraCrowdResult(
            stop: stop, unguided: plain, guided: guide, savedSec: plain.dwellSec - guide.dwellSec,
            improvementPermille: improvement)
    }
}

/// One standard case's outcome.
struct TraDoorCaseResult: Sendable, Equatable, Codable {
    let id: String
    let expected: String
    let actual: String
}

/// Runs the sixteen standard cases.
enum TraDoorStandardCaseRunner {
    private typealias Registry = TraCarriageDoorPlatformRegistry

    static func output(for standard: TraDoorStandardCase) -> String {
        guard let scenario = Registry.scenario(id: standard.scenario),
              let formation = Registry.formation(scenario.formation),
              let platform = Registry.platform(id: scenario.platform) else {
            return "unknownScenario(\(standard.scenario))"
        }
        let stop = TraPlatformFitChecker.check(
            formation: formation, platform: platform, platformLengthCm: standard.platformLengthOverrideCm,
            policy: scenario.stopPolicy, headCm: scenario.headCm)
        switch scenario.kind {
        case .stop:
            return stop.formatted
        case .crowd:
            return TraBoardingCrowdModel.evaluate(
                formation: formation, platform: platform, stop: stop,
                boarding: standard.boardingOverride ?? scenario.boardingPassengers,
                alighting: scenario.alightingPassengers
            ).formatted
        }
    }

    static func results() -> [TraDoorCaseResult] {
        Registry.standardCases.map { TraDoorCaseResult(id: $0.id, expected: $0.expected, actual: output(for: $0)) }
    }

    /// The ids of the cases whose output differs from the registry.
    static func mismatches() -> [String] {
        results().filter { $0.actual != $0.expected }.map(\.id)
    }
}

import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1529: TRA formations' doors on a platform, selective door
/// operation, the accessible and 騰雲座艙 cars, and the platform car guide's
/// effect on the slowest door (TraCarriageDoorPlatformSpec.swift and
/// TraCarriageDoorPlatformEngine.swift).
final class TraCarriageDoorPlatformTests: XCTestCase {
    private typealias Registry = TraCarriageDoorPlatformRegistry

    /// The sixteen outputs exactly as decision 1529's table and the audit
    /// tool (tools/taiwan-rail/tra_carriage_door_platform_audit.py) hold them.
    private static let pythonOutputs: [String: String] = [
        "C01": "allDoorsOpen vehicles=12 openCars=12/12 doors=24/24 closed=- overhang=0/0 accessible=7:ramp gap=150 business=6:on",
        "C02": "allDoorsOpen vehicles=8 openCars=8/8 doors=24/24 closed=- overhang=0/0 accessible=5:ramp gap=250 business=-",
        "C03": "allDoorsOpen vehicles=14 openCars=12/12 doors=24/24 closed=- overhang=0/0 accessible=13:level gap=9550 business=-",
        "C04": "rejected(overhang,accessibleOff) vehicles=14 openCars=0/12 doors=0/24 closed=all overhang=6300/6300 accessible=13:off gap=- business=-",
        "C05": "selectiveDoorOperation vehicles=12 openCars=10/12 doors=20/24 closed=1,12 overhang=2000/2000 accessible=7:ramp gap=650 business=6:on",
        "C06": "rejected(overhang) vehicles=12 openCars=0/12 doors=0/24 closed=all overhang=3000/3000 accessible=7:ramp gap=450 business=6:off",
        "C07": "allDoorsOpen vehicles=8 openCars=8/8 doors=14/14 closed=- overhang=600/600 accessible=4:ramp gap=- business=-",
        "C08": "allDoorsOpen vehicles=4 openCars=4/4 doors=12/12 closed=- overhang=0/0 accessible=2:ramp gap=- business=-",
        "C09": "crowd doors=30 unguided=108s@car4 guided=77s@car4 dwell=116/85 saved=31s improve=287‰ overload=1787/1281‰",
        "C10": "crowd doors=24 unguided=105s@car5 guided=81s@car5 dwell=113/89 saved=24s improve=228‰ overload=1566/1214‰",
        "C11": "crowd doors=24 unguided=69s@car1 guided=51s@car1 dwell=77/59 saved=18s improve=260‰ overload=1682/1243‰",
        "C12": "crowd doors=24 unguided=67s@car7 guided=56s@car7 dwell=75/64 saved=11s improve=164‰ overload=1336/1120‰",
        "C13": "rejected(overhang) vehicles=12 openCars=0/12 doors=0/24 closed=all overhang=2001/2001 accessible=7:ramp gap=651 business=6:off",
        "C14": "crowd doors=30 unguided=28s@car4 guided=24s@car4 dwell=36/32 saved=4s improve=142‰ overload=1300/1107‰",
        "C15": "selectiveDoorOperation vehicles=8 openCars=6/8 doors=12/14 closed=1,8 overhang=2100/2100 accessible=4:level gap=- business=-",
        "C16": "allDoorsOpen vehicles=8 openCars=8/8 doors=14/14 closed=- overhang=601/600 accessible=4:ramp gap=- business=-",
    ]

    private func formation(_ id: TraFormationID) throws -> TraFormation {
        try XCTUnwrap(Registry.formation(id))
    }

    private func platform(_ id: String) throws -> TraPlatform {
        try XCTUnwrap(Registry.platform(id: id))
    }

    // MARK: - Formations

    func testSixFormationsHaveTheirLengthsAndDoors() throws {
        let expected: [(TraFormationID, Int, Int, Int)] = [
            (.emu500Quad, 4, 8_000, 12),
            (.emu800Commuter, 8, 16_000, 24),
            (.emu900Commuter, 10, 20_000, 30),
            (.puyumaTilting, 8, 16_200, 14),
            (.emu3000Express, 12, 24_000, 24),
            (.ppChuKuang12, 14, 27_600, 24),
        ]
        XCTAssertEqual(Registry.formations.map(\.id), TraFormationID.allCases)
        for (id, vehicles, length, doors) in expected {
            let formation = try formation(id)
            XCTAssertEqual(formation.cars.count, vehicles, id.rawValue)
            XCTAssertEqual(TraPlatformFitChecker.length(of: formation), length, id.rawValue)
            XCTAssertEqual(formation.declaredLengthM * Registry.centimetresPerMetre, length, id.rawValue)
            let perSide = formation.cars.compactMap { Registry.carType(id: $0)?.doorsPerSide }.reduce(0, +)
            XCTAssertEqual(perSide, doors, id.rawValue)
        }
        for id in [TraFormationID.emu500Quad, .emu800Commuter, .emu900Commuter] {
            for typeID in try formation(id).cars {
                XCTAssertEqual(Registry.carType(id: typeID)?.doorsPerSide, 3, typeID)
            }
        }
        for typeID in try formation(.emu3000Express).cars {
            XCTAssertEqual(Registry.carType(id: typeID)?.doorsPerSide, 2, typeID)
        }
        let emu3000 = try formation(.emu3000Express)
        XCTAssertEqual(emu3000.businessCar, 6)
        XCTAssertEqual(emu3000.accessibleCar, 7)
        XCTAssertEqual(Registry.formations.filter { $0.businessCar != 0 }.map(\.id), [.emu3000Express])
    }

    func testPuyumaEndCarsAreMirrorImages() throws {
        let cars = try formation(.puyumaTilting).cars
        let front = try XCTUnwrap(Registry.carType(id: cars[0]))
        let rear = try XCTUnwrap(Registry.carType(id: cars[7]))
        XCTAssertEqual(front.doorsPerSide, 1)
        XCTAssertEqual(rear.doorsPerSide, 1)
        XCTAssertEqual(front.lengthCm, rear.lengthCm)
        XCTAssertEqual(front.doorOffsetsCm, rear.doorOffsetsCm.reversed().map { rear.lengthCm - $0 })
        for typeID in cars[1...6] {
            XCTAssertEqual(Registry.carType(id: typeID)?.doorsPerSide, 2, typeID)
        }
    }

    func testPowerCarsHaveNoPassengerDoorAndNoGuideSign() throws {
        let pp = try formation(.ppChuKuang12)
        XCTAssertEqual(pp.cars.first, "e1000PowerCar")
        XCTAssertEqual(pp.cars.last, "e1000PowerCar")
        let power = try XCTUnwrap(Registry.carType(id: "e1000PowerCar"))
        XCTAssertTrue(power.isLocomotive)
        XCTAssertEqual(power.doorsPerSide, 0)
        XCTAssertEqual(power.source, .publicRailwayFact)
        for type in Registry.carTypes where !type.isLocomotive {
            XCTAssertGreaterThan(type.doorsPerSide, 0, type.id)
        }
        let stop = TraPlatformFitChecker.check(formation: pp, platform: try platform("ppLong300"), policy: .centered)
        XCTAssertEqual(stop.verdict, .allDoorsOpen)
        XCTAssertEqual(stop.cars.count, 14)
        XCTAssertEqual(stop.passengerCars, 12)
        XCTAssertEqual(stop.openCars, Array(2...13))
        let signs = TraPlatformFitChecker.guideSigns(for: stop, formation: pp)
        XCTAssertEqual(signs.count, 24)
        XCTAssertFalse(signs.contains { $0.car == 1 || $0.car == 14 })
    }

    // MARK: - Platform fit and selective door operation

    func testFlushStopOpensEveryDoor() throws {
        let emu500 = try formation(.emu500Quad)
        let simple = try platform("simple80")
        let flush = TraPlatformFitChecker.check(formation: emu500, platform: simple, policy: .headAt, headCm: 0)
        XCTAssertEqual(flush.verdict, .allDoorsOpen)
        XCTAssertEqual(flush.frontOverhangCm, 0)
        XCTAssertEqual(flush.rearOverhangCm, 0)
        XCTAssertEqual(flush.openDoors, 12)
        let late = TraPlatformFitChecker.check(formation: emu500, platform: simple, policy: .headAt, headCm: 1)
        XCTAssertEqual(late.rearOverhangCm, 1)
        XCTAssertEqual(late.verdict, .allDoorsOpen)
        XCTAssertTrue(TraPlatformFitChecker.doorWithin(centre: 65, width: 130, low: 0, high: 8_000))
        XCTAssertFalse(TraPlatformFitChecker.doorWithin(centre: 64, width: 130, low: 0, high: 8_000))
    }

    func testSelectiveDoorOperationAllowsExactlyOneVehicleOfOverhang() throws {
        let emu3000 = try formation(.emu3000Express)
        let small = try platform("small200")
        let sdo = TraPlatformFitChecker.check(formation: emu3000, platform: small, policy: .centered)
        XCTAssertEqual(sdo.verdict, .selectiveDoorOperation)
        XCTAssertEqual(sdo.lockedCars, [1, 12])
        XCTAssertEqual(sdo.openCars, Array(2...11))
        XCTAssertEqual(sdo.openDoors, 20)
        XCTAssertEqual(sdo.frontOverhangCm, 2_000)
        XCTAssertEqual(sdo.businessState, .on)
        for length in [19_999, 19_998] {
            let short = TraPlatformFitChecker.check(
                formation: emu3000, platform: small, platformLengthCm: length, policy: .centered)
            XCTAssertEqual(short.verdict, .rejected, "\(length)")
            XCTAssertEqual(short.reasons, [.overhang], "\(length)")
            XCTAssertEqual(short.openDoors, 0, "\(length)")
            XCTAssertEqual(short.businessState, .off, "\(length)")
        }
        let tooShort = TraPlatformFitChecker.check(
            formation: emu3000, platform: try platform("commuter180"), policy: .centered)
        XCTAssertEqual(tooShort.verdict, .rejected)
        XCTAssertEqual(tooShort.frontOverhangCm, 3_000)
    }

    func testPuyumaOverhangsWithInnerSingleDoorsStillOpen() throws {
        let puyuma = try formation(.puyumaTilting)
        let third = try platform("thirdClass150")
        let stop = TraPlatformFitChecker.check(formation: puyuma, platform: third, policy: .centered)
        XCTAssertEqual(stop.verdict, .allDoorsOpen)
        XCTAssertEqual(stop.frontOverhangCm, 600)
        XCTAssertEqual(stop.rearOverhangCm, 600)
        let boundary = TraPlatformFitChecker.check(
            formation: puyuma, platform: third, platformLengthCm: 12_000, policy: .centered)
        XCTAssertEqual(boundary.verdict, .selectiveDoorOperation)
        XCTAssertEqual(boundary.lockedCars, [1, 8])
        XCTAssertEqual(boundary.frontOverhangCm, 2_100)
        XCTAssertEqual(boundary.accessibleState, .level)
    }

    func testCentredHeadUsesFloorDivision() throws {
        XCTAssertEqual(TraPlatformFitChecker.floorDiv(-1_201, 2), -601)
        XCTAssertEqual(TraPlatformFitChecker.floorDiv(1_201, 2), 600)
        XCTAssertEqual(TraPlatformFitChecker.floorDiv(-1_200, 2), -600)
        XCTAssertEqual(TraPlatformFitChecker.ceilDiv(61, 60), 2)
        XCTAssertEqual(TraPlatformFitChecker.ceilDiv(60, 60), 1)
        let stop = TraPlatformFitChecker.check(
            formation: try formation(.puyumaTilting), platform: try platform("thirdClass150"),
            platformLengthCm: 14_999, policy: .centered)
        XCTAssertEqual(stop.headCm, -601)
        XCTAssertEqual(stop.frontOverhangCm, 601)
        XCTAssertEqual(stop.rearOverhangCm, 600)
    }

    // MARK: - Accessible and business cars

    func testEMU3000AtTheBigStationMarksCarSixAndCarSevenAtTheElevator() throws {
        let emu3000 = try formation(.emu3000Express)
        let stop = TraPlatformFitChecker.check(formation: emu3000, platform: try platform("bigStation260"), policy: .centered)
        XCTAssertEqual(stop.verdict, .allDoorsOpen)
        XCTAssertEqual(stop.headCm, 1_000)
        XCTAssertEqual(stop.businessState, .on)
        XCTAssertEqual(stop.accessibleState, .ramp)
        XCTAssertEqual(stop.accessibleDoorCentreCm, 13_150)
        XCTAssertEqual(stop.elevatorGapCm, 150)
        let signs = TraPlatformFitChecker.guideSigns(for: stop, formation: emu3000)
        XCTAssertEqual(signs.count, 24)
        XCTAssertEqual(signs.filter { $0.kind == .business }.map(\.car), [6, 6])
        XCTAssertEqual(signs.filter { $0.kind == .accessible }.map(\.positionCm), [13_150])
    }

    func testAccessibleCarOffThePlatformIsRejected() throws {
        let stop = TraPlatformFitChecker.check(
            formation: try formation(.ppChuKuang12), platform: try platform("thirdClass150"), policy: .centered)
        XCTAssertEqual(stop.verdict, .rejected)
        XCTAssertEqual(stop.reasons, [.overhang, .accessibleOff])
        XCTAssertEqual(stop.accessibleState, .off)
        XCTAssertNil(stop.elevatorGapCm)
        XCTAssertEqual(stop.openCars, [])
    }

    // MARK: - Crowd and the car guide

    func testCarGuideShortensTheSlowestDoorAtTaipei() throws {
        let scenario = try XCTUnwrap(Registry.scenario(id: "S09"))
        let formation = try formation(scenario.formation)
        let platform = try platform(scenario.platform)
        let stop = TraPlatformFitChecker.check(formation: formation, platform: platform, policy: scenario.stopPolicy)
        let result = TraBoardingCrowdModel.evaluate(
            formation: formation, platform: platform, stop: stop,
            boarding: scenario.boardingPassengers, alighting: scenario.alightingPassengers)
        let plain = try XCTUnwrap(result.unguided)
        let guide = try XCTUnwrap(result.guided)
        XCTAssertTrue((4...6).contains(plain.bottleneckCar))
        XCTAssertLessThan(guide.bottleneckSec, plain.bottleneckSec)
        XCTAssertLessThan(guide.overloadPermille, plain.overloadPermille)
        XCTAssertEqual(result.savedSec, plain.dwellSec - guide.dwellSec)
        XCTAssertEqual(plain.dwellSec, max(Registry.minimumDwellSec, plain.bottleneckSec + Registry.doorCycleSec))
        XCTAssertEqual(plain.doors.count, 30)
    }

    func testGuideNeverSlowsAnyCrowdScenario() throws {
        for scenario in Registry.scenarios where scenario.kind == .crowd {
            let formation = try formation(scenario.formation)
            let platform = try platform(scenario.platform)
            let stop = TraPlatformFitChecker.check(formation: formation, platform: platform, policy: scenario.stopPolicy)
            for boarding in [0, 120, scenario.boardingPassengers, 2_000] {
                let result = TraBoardingCrowdModel.evaluate(
                    formation: formation, platform: platform, stop: stop,
                    boarding: boarding, alighting: scenario.alightingPassengers)
                let plain = try XCTUnwrap(result.unguided)
                let guide = try XCTUnwrap(result.guided)
                XCTAssertLessThanOrEqual(guide.bottleneckSec, plain.bottleneckSec, "\(scenario.id) \(boarding)")
                XCTAssertGreaterThanOrEqual(result.savedSec, 0, "\(scenario.id) \(boarding)")
                XCTAssertGreaterThanOrEqual(guide.dwellSec, Registry.minimumDwellSec)
            }
        }
    }

    func testBusinessShareBoardsOnlyCarSix() throws {
        let scenario = try XCTUnwrap(Registry.scenario(id: "S10"))
        let formation = try formation(scenario.formation)
        let platform = try platform(scenario.platform)
        let stop = TraPlatformFitChecker.check(formation: formation, platform: platform, policy: .centered)
        let pass = TraBoardingCrowdModel.pass(
            formation: formation, platform: platform, stop: stop, boarding: 600, alighting: 200,
            concentration: Registry.unguidedConcentrationPermille)
        let business = pass.doors.filter { $0.car == 6 }
        XCTAssertEqual(business.count, 2)
        let expected = 600 * Registry.businessSharePermille * 1_000_000 / 2 + 200 * Registry.loadScale / 24
        XCTAssertEqual(business.map(\.loadNano), [expected, expected])
        let total = pass.doors.reduce(0) { $0 + $1.loadNano }
        XCTAssertLessThanOrEqual(total, 800 * Registry.loadScale)
        XCTAssertGreaterThan(total, 800 * Registry.loadScale - 1_000)
    }

    func testRejectedStopHasNoCrowd() throws {
        let formation = try formation(.ppChuKuang12)
        let platform = try platform("thirdClass150")
        let stop = TraPlatformFitChecker.check(formation: formation, platform: platform, policy: .centered)
        let result = TraBoardingCrowdModel.evaluate(
            formation: formation, platform: platform, stop: stop, boarding: 300, alighting: 100)
        XCTAssertNil(result.unguided)
        XCTAssertEqual(result.formatted, "crowd rejected(overhang,accessibleOff)")
    }

    // MARK: - Registry

    func testConstantsCarryTheirSources() {
        XCTAssertEqual(
            Registry.constants.filter { $0.source == .exactMath }.map(\.name),
            ["permilleDenominator", "secondsPerMinute", "centimetresPerMetre", "loadScale", "maxOverhangVehicles"])
        XCTAssertEqual(Registry.maxOverhangVehicles, 1)
        let defaults = Set(Registry.constants.filter { $0.source == .gameDefault }.map(\.name))
        XCTAssertTrue(defaults.isSuperset(of: [
            "wideDoorFlowPerMinute", "narrowDoorFlowPerMinute", "businessSharePermille",
        ]))
        XCTAssertLessThan(Registry.guidedConcentrationPermille, Registry.unguidedConcentrationPermille)
        XCTAssertEqual(Registry.grades.map(\.grade), TraPlatformGrade.allCases)
        for platform in Registry.platforms {
            XCTAssertEqual(platform.accessPoints.reduce(0) { $0 + $1.sharePermille }, 1_000, platform.id)
            XCTAssertTrue(platform.rampStartCm < platform.rampEndCm && platform.rampEndCm <= platform.effectiveLengthCm)
            let rule = try? XCTUnwrap(Registry.gradeRule(for: platform.grade))
            XCTAssertGreaterThanOrEqual(
                platform.effectiveLengthCm, (rule?.minimumEffectiveLengthM ?? 0) * Registry.centimetresPerMetre, platform.id)
        }
        XCTAssertEqual(Registry.scenarios.map(\.id), (1...12).map { String(format: "S%02d", $0) })
    }

    func testSixteenStandardCasesMatchTheRegistryAndThePythonAudit() {
        let results = TraDoorStandardCaseRunner.results()
        XCTAssertEqual(results.count, 16)
        XCTAssertEqual(results.map(\.id), (1...16).map { String(format: "C%02d", $0) })
        for result in results {
            XCTAssertEqual(result.actual, result.expected, result.id)
            XCTAssertEqual(result.actual, Self.pythonOutputs[result.id], result.id)
        }
        XCTAssertEqual(TraDoorStandardCaseRunner.mismatches(), [])
        XCTAssertEqual(TraPlatformFitChecker.formulaVersion, "tra-carriage-door-platform-v1")
    }

    func testRegistryRoundTripsThroughCodable() throws {
        let formations = try JSONDecoder().decode(
            [TraFormation].self, from: JSONEncoder().encode(Registry.formations))
        XCTAssertEqual(formations, Registry.formations)
        let platforms = try JSONDecoder().decode([TraPlatform].self, from: JSONEncoder().encode(Registry.platforms))
        XCTAssertEqual(platforms, Registry.platforms)
        let cases = try JSONDecoder().decode(
            [TraDoorStandardCase].self, from: JSONEncoder().encode(Registry.standardCases))
        XCTAssertEqual(cases, Registry.standardCases)
        let stop = TraPlatformFitChecker.check(
            formation: try formation(.emu3000Express), platform: try platform("small200"), policy: .centered)
        XCTAssertEqual(try JSONDecoder().decode(TraStopResult.self, from: JSONEncoder().encode(stop)), stop)
    }
}

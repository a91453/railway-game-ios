import XCTest
@testable import GamePresentation

/// Decision 1518: the station crowd flow contract
/// (`Map3DStationCrowdFlowRegistry`, `Map3DStationCrowdFlowEngine`).
final class Map3DStationCrowdFlowTests: XCTestCase {
    private typealias Registry = Map3DStationCrowdFlowRegistry
    private typealias Engine = Map3DStationCrowdFlowEngine

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func input(
        waiting: Int, area: Int = 100, width: Int = 9_000, island: Bool = true, cars: Int = 4, doors: Int = 4
    ) -> Map3DStationCrowdPlatformInput {
        Map3DStationCrowdPlatformInput(
            waitingPassengers: waiting, usableAreaSqm: area, platformWidthMm: width,
            isIslandPlatform: island, carCount: cars, doorsPerCar: doors
        )
    }

    // MARK: - Registry

    func testRegistryIsComplete() {
        XCTAssertEqual(Registry.densityThresholds.map(\.level), Map3DStationCrowdDensityLevel.allCases)
        XCTAssertEqual(Registry.densityThresholds.map(\.fromPer100Sqm), [0, 25, 80, 160, 280])
        XCTAssertEqual(Registry.deviceBudgets.map(\.tier), Map3DStationCrowdDeviceTier.allCases)
        XCTAssertEqual(Registry.deviceBudgets.map(\.maxScenePedestrians), [240, 420, 720, 1_200])
        XCTAssertEqual(Registry.maxPlatformActors, 96)
        XCTAssertEqual(Registry.yellowLineSetbackMm, 800)
        XCTAssertEqual(Registry.minSafeQueueDepthMm, 1_200)
        XCTAssertEqual(Registry.queueSpacingMm, 550)
        XCTAssertEqual(Registry.minFocusedStationSharePermille, 400)
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Set(Registry.scenarios.map(\.id)).count, 12)
        XCTAssertEqual(Set(Registry.scenarios.map(\.region)), Set(Map3DStationCrowdRegion.allCases))
        XCTAssertTrue(Registry.scenarios.allSatisfy { $0.status == .gameDefault })
        XCTAssertEqual(Registry.cases.map(\.id), (1...16).map { $0 < 10 ? "C0\($0)" : "C\($0)" })
        XCTAssertEqual(Registry.cases.filter { $0.kind == .platform }.count, 10)
        XCTAssertEqual(Registry.cases.filter { $0.kind == .scene }.count, 2)
        XCTAssertEqual(Registry.cases.filter { $0.kind == .lod }.count, 4)
        XCTAssertEqual(Set(Registry.tunables.map(\.key)).count, Registry.tunables.count)
        XCTAssertEqual(Registry.pending.count, 20)
        XCTAssertTrue(Registry.formulas.allSatisfy { $0.status == .exactMath })
        for key in ["maxPlatformActors", "yellowLineSetbackMm", "gb4MaxScenePedestrians", "gb12PlusMaxScenePedestrians"] {
            XCTAssertTrue(Registry.pending.contains { $0.key == key }, key)
        }
    }

    func testRegistryRoundTripsThroughCodable() throws {
        let data = try JSONEncoder().encode(Registry.cases)
        XCTAssertEqual(try JSONDecoder().decode([Map3DStationCrowdCase].self, from: data), Registry.cases)
        let scenarios = try JSONEncoder().encode(Registry.scenarios)
        XCTAssertEqual(try JSONDecoder().decode([Map3DStationCrowdScenario].self, from: scenarios), Registry.scenarios)
    }

    // MARK: - 1. Density and figures

    func testDensityLevelBoundaries() throws {
        let pairs: [(Int, Map3DStationCrowdDensityLevel)] = [
            (0, .sparse), (24, .sparse), (25, .comfortable), (79, .comfortable), (80, .busy),
            (159, .busy), (160, .crowded), (279, .crowded), (280, .crushWarning), (10_000, .crushWarning),
        ]
        for (density, level) in pairs {
            XCTAssertEqual(Engine.densityLevel(densityPer100Sqm: density), level, "\(density)")
            // The same density from people on exactly 100 m².
            let result = try Engine.evaluatePlatform(input(waiting: density))
            XCTAssertEqual(result.densityPer100Sqm, density)
            XCTAssertEqual(result.level, level)
            XCTAssertEqual(result.platformOvercrowded, level == .crushWarning)
        }
        XCTAssertEqual(try Engine.densityPer100Sqm(waitingPassengers: 7, usableAreaSqm: 3), 233)
        XCTAssertThrowsError(try Engine.densityPer100Sqm(waitingPassengers: 1, usableAreaSqm: 0))
        XCTAssertThrowsError(try Engine.densityPer100Sqm(waitingPassengers: -1, usableAreaSqm: 10))
    }

    func testRepresentativeFigures() {
        XCTAssertEqual(Engine.desiredActors(waitingPassengers: 0), 0)
        XCTAssertEqual(Engine.desiredActors(waitingPassengers: 3), 3)
        XCTAssertEqual(Engine.desiredActors(waitingPassengers: 12), 12)
        XCTAssertEqual(Engine.desiredActors(waitingPassengers: 20), 20)
        XCTAssertEqual(Engine.desiredActors(waitingPassengers: 21), 20)
        XCTAssertEqual(Engine.desiredActors(waitingPassengers: 24), 21)
        XCTAssertEqual(Engine.desiredActors(waitingPassengers: 323), 95)
        XCTAssertEqual(Engine.desiredActors(waitingPassengers: 324), 96)
        XCTAssertEqual(Engine.desiredActors(waitingPassengers: 1_000_000), 96)
        var previous = 0
        for waiting in 0...2_000 {
            let actors = Engine.desiredActors(waitingPassengers: waiting)
            XCTAssertGreaterThanOrEqual(actors, previous)
            XCTAssertLessThanOrEqual(actors, min(waiting, Registry.maxPlatformActors))
            previous = actors
        }
    }

    // MARK: - 2. Yellow line and doors

    func testYellowLineSetbackBoundary() throws {
        // Island: two setbacks of 800 mm; side: one.
        let island1199 = try Engine.evaluatePlatform(input(waiting: 30, width: 2_799, island: true))
        let island1200 = try Engine.evaluatePlatform(input(waiting: 30, width: 2_800, island: true))
        let side1199 = try Engine.evaluatePlatform(input(waiting: 30, width: 1_999, island: false))
        let side1200 = try Engine.evaluatePlatform(input(waiting: 30, width: 2_000, island: false))
        XCTAssertEqual(island1199.queueDepthMm, 1_199)
        XCTAssertEqual(island1199.queueFile, .narrowPlatformSingleFile)
        XCTAssertEqual(island1199.laneCenterOffsetsMm, [1_075])
        XCTAssertEqual(island1200.queueDepthMm, 1_200)
        XCTAssertEqual(island1200.queueFile, .doubleFile)
        XCTAssertEqual(island1200.laneCenterOffsetsMm, [1_075, 1_625])
        XCTAssertEqual(side1199.queueFile, .narrowPlatformSingleFile)
        XCTAssertEqual(side1200.queueFile, .doubleFile)
        for result in [island1199, island1200, side1199, side1200] {
            XCTAssertTrue(result.withinYellowLine)
            XCTAssertTrue(result.laneCenterOffsetsMm.allSatisfy { $0 - Registry.queueSpacingMm / 2 >= Registry.yellowLineSetbackMm })
        }
        // Not even one file between the lines.
        XCTAssertThrowsError(try Engine.evaluatePlatform(input(waiting: 1, width: 2_149, island: true))) {
            XCTAssertEqual($0 as? Map3DStationCrowdFlowError, .platformTooNarrowForQueue(queueDepthMm: 549))
        }
        XCTAssertNoThrow(try Engine.evaluatePlatform(input(waiting: 1, width: 2_150, island: true)))
        XCTAssertThrowsError(try Engine.evaluatePlatform(input(waiting: 1, cars: 17)))
        XCTAssertThrowsError(try Engine.evaluatePlatform(input(waiting: 1, doors: 1)))
        XCTAssertThrowsError(try Engine.evaluatePlatform(input(waiting: 1, doors: 5)))
    }

    func testDoorZonesConserveEveryFigure() throws {
        XCTAssertEqual(Engine.doorZoneWeightsPermille(carCount: 1, doorsPerCar: 2), [1_250, 1_250])
        XCTAssertEqual(Engine.doorZoneWeightsPermille(carCount: 3, doorsPerCar: 2), [800, 800, 1_250, 1_250, 800, 800])
        XCTAssertEqual(Engine.doorZoneWeightsPermille(carCount: 4, doorsPerCar: 2), [800, 800, 1_250, 1_250, 1_250, 1_250, 800, 800])
        for waiting in stride(from: 0, through: 1_200, by: 13) {
            for cars in Registry.carCountRange {
                for doors in Registry.doorsPerCarRange {
                    let result = try Engine.evaluatePlatform(input(waiting: waiting, cars: cars, doors: doors))
                    XCTAssertEqual(result.doorZoneActors.count, cars * doors)
                    XCTAssertEqual(result.doorZoneActors.reduce(0, +), result.desiredActors)
                    XCTAssertFalse(result.doorZoneActors.contains { $0 < 0 })
                }
            }
        }
        XCTAssertEqual(Engine.partition(total: 7, weights: [1, 1, 1]), [3, 2, 2])
        XCTAssertEqual(Engine.partition(total: 0, weights: [5, 5]), [0, 0])
    }

    // MARK: - 3. Scene budget and distance

    func testDistanceLODBoundaries() {
        XCTAssertEqual(Engine.lod(cameraDistanceM: 0), .animatedFull)
        XCTAssertEqual(Engine.lod(cameraDistanceM: 139), .animatedFull)
        XCTAssertEqual(Engine.lod(cameraDistanceM: 140), .staticBillboardOrLowPoly)
        XCTAssertEqual(Engine.lod(cameraDistanceM: 379), .staticBillboardOrLowPoly)
        XCTAssertEqual(Engine.lod(cameraDistanceM: 380), .culled)
    }

    func testFourGigabyteSceneKeepsTheCapAndTheFocusFloor() throws {
        let stations = (0..<8).map {
            Map3DStationCrowdSceneStation(
                stationID: "s\($0)", desiredActors: 96, cameraDistanceM: 20 + $0 * 40, isFocusedStation: $0 == 5
            )
        }
        let result = try Engine.allocateScene(tier: .gb4, stations: stations)
        XCTAssertLessThanOrEqual(result.drawn, 240)
        XCTAssertEqual(result.drawn, 240)
        XCTAssertEqual(result.focusFloor, 96)
        XCTAssertGreaterThanOrEqual(result.focusDrawn * 1_000, 400 * 240)
        XCTAssertEqual(result.allocations.first?.stationID, "s5")
        for allocation in result.allocations {
            XCTAssertLessThanOrEqual(allocation.drawnActors, allocation.lod == .culled ? 0 : allocation.desiredActors)
        }
    }

    func testEveryTierStaysWithinItsCap() throws {
        for tier in Map3DStationCrowdDeviceTier.allCases {
            let cap = Registry.maxScenePedestrians(tier)
            for count in [1, 3, 7, 16] {
                let stations = (0..<count).map {
                    Map3DStationCrowdSceneStation(
                        stationID: "st-\($0)", desiredActors: 37 + ($0 * 53) % 300, cameraDistanceM: ($0 * 61) % 420,
                        isFocusedStation: $0 == count / 2
                    )
                }
                let result = try Engine.allocateScene(tier: tier, stations: stations)
                XCTAssertLessThanOrEqual(result.drawn, cap)
                XCTAssertEqual(result.drawn, min(cap, result.totalDemand))
                XCTAssertGreaterThanOrEqual(result.focusDrawn, result.focusFloor)
                XCTAssertEqual(result.animatedDrawn + result.staticDrawn, result.drawn)
                // The order of the input does not matter.
                XCTAssertEqual(try Engine.allocateScene(tier: tier, stations: stations.reversed()), result)
            }
        }
        XCTAssertThrowsError(try Engine.allocateScene(tier: .gb4, stations: [
            Map3DStationCrowdSceneStation(stationID: "a", desiredActors: 1, cameraDistanceM: 1, isFocusedStation: true),
            Map3DStationCrowdSceneStation(stationID: "b", desiredActors: 1, cameraDistanceM: 1, isFocusedStation: true),
        ]))
        XCTAssertThrowsError(try Engine.allocateScene(tier: .gb4, stations: [
            Map3DStationCrowdSceneStation(stationID: "a", desiredActors: 1, cameraDistanceM: 1, isFocusedStation: false),
            Map3DStationCrowdSceneStation(stationID: "a", desiredActors: 1, cameraDistanceM: 2, isFocusedStation: false),
        ]))
    }

    // MARK: - 4. The 16 cases

    func testSixteenStandardCasesMatchCharacterForCharacter() throws {
        for standardCase in Registry.cases {
            XCTAssertEqual(try Engine.format(standardCase), standardCase.expected, standardCase.id)
        }
        XCTAssertEqual(Engine.selfCheck(), [])
        let c01 = try XCTUnwrap(Registry.cases.first { $0.id == "C01" }?.platform)
        let shinjuku = try Engine.evaluatePlatform(c01)
        XCTAssertEqual(shinjuku.level, .crushWarning)
        XCTAssertEqual(shinjuku.desiredActors, 96)
        XCTAssertEqual(shinjuku.totalDoorZones, 40)
        let c05 = try XCTUnwrap(Registry.cases.first { $0.id == "C05" }?.platform)
        XCTAssertEqual(try Engine.evaluatePlatform(c05).desiredActors, 6)
        let c09 = try XCTUnwrap(Registry.cases.first { $0.id == "C09" }?.platform)
        XCTAssertEqual(try Engine.evaluatePlatform(c09).doorZoneActors, Array(repeating: 0, count: 64))
    }

    /// The decision's block and the audit's inputs say the same as Swift:
    /// the audit recomputes the lines from its own copy of the inputs.
    func testDecisionAndAuditAgreeWithSwift() throws {
        let decision = Self.root.appendingPathComponent("docs/decisions/1518.md")
        let audit = Self.root.appendingPathComponent("tools/map3d-preview/station_crowd_flow_audit.py")
        guard FileManager.default.fileExists(atPath: decision.path), FileManager.default.fileExists(atPath: audit.path) else {
            throw XCTSkip("decision 1518 or its audit is not beside this checkout")
        }
        let markdown = try String(contentsOf: decision, encoding: .utf8)
        let block = try XCTUnwrap(markdown.components(separatedBy: "<!-- crowd-cases:begin -->").dropFirst().first?
            .components(separatedBy: "<!-- crowd-cases:end -->").first)
        let lines = block.split(separator: "\n").map(String.init).filter { $0.hasPrefix("C") }
        XCTAssertEqual(lines, Registry.cases.map(\.expected))

        let python = try String(contentsOf: audit, encoding: .utf8)
        func flag(_ value: Bool) -> String { value ? "True" : "False" }
        for standardCase in Registry.cases {
            switch standardCase.kind {
            case .platform:
                let p = try XCTUnwrap(standardCase.platform)
                let scenario = standardCase.scenarioID.map { "\"\($0)\"" } ?? "None"
                let row = "\"\(standardCase.id)\": (\(scenario), \(p.waitingPassengers), \(p.usableAreaSqm), "
                    + "\(p.platformWidthMm), \(flag(p.isIslandPlatform)), \(p.carCount), \(p.doorsPerCar)),"
                XCTAssertTrue(python.contains(row), row)
            case .scene:
                for station in standardCase.stations {
                    let row = "(\"\(station.stationID)\", \(station.desiredActors), \(station.cameraDistanceM), \(flag(station.isFocusedStation))),"
                    XCTAssertTrue(python.contains(row), row)
                }
            case .lod:
                let distance = try XCTUnwrap(standardCase.distanceM)
                XCTAssertTrue(python.contains("\"\(standardCase.id)\": \(distance)"), standardCase.id)
            }
        }
        for tunable in Registry.tunables {
            XCTAssertTrue(python.contains("\"\(tunable.key)\": \(tunable.value)"), tunable.key)
            XCTAssertTrue(markdown.contains("- `\(tunable.key)` = \(tunable.value)"), tunable.key)
        }
    }
}

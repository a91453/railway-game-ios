import XCTest
@testable import GameCore
@testable import GamePresentation

final class Map3DRouteBusesTests: XCTestCase {
    func testAllVehicleTiersExistInStandardModelPackAndStandardRemainsLast() throws {
        let pack = Map3DModelPack.standard
        for kind in BusVehicleKind.allCases {
            let name = Map3DRouteBuses.modelName(for: kind)
            let idx = try XCTUnwrap(pack.index(of: name), "Missing route bus model for \(kind)")
            let model = pack.models[idx]
            XCTAssertGreaterThan(model.triangleCount, 0, "\(kind) has empty mesh")
            // Every route bus must expose route-tintable accent vertices (alpha == 0).
            XCTAssertTrue(model.vertices.contains { ($0.color >> 24) == 0 }, "\(kind) missing route-tintable accent vertices")
        }
        let lastPlain = pack.models.last { !$0.name.hasPrefix(Map3DTrainLights.prefix) }
        XCTAssertEqual(lastPlain?.name, Map3DLowFloorBus.routeModelName)
    }

    func testStudioArticulatedBusMeshNearAndFarBudgets() {
        let near = Map3DRouteBuses.articulatedModel(far: false)
        let far = Map3DRouteBuses.articulatedModel(far: true)
        XCTAssertEqual(near.triangleCount, 2_692)
        XCTAssertEqual(far.triangleCount, 1_322)
        XCTAssertLessThan(far.triangleCount * 2, near.triangleCount)
        XCTAssertEqual(near.maximum.x - near.minimum.x, far.maximum.x - far.minimum.x, accuracy: 0.002)
        XCTAssertEqual(near.maximum.z - near.minimum.z, far.maximum.z - far.minimum.z, accuracy: 0.002)
        XCTAssertFalse(near.vertices.contains { $0.layer == Map3DVertex.trainGlass })
        XCTAssertTrue(near.vertices.contains { $0.layer == Map3DVertex.glowing })
    }

    func testBusMotionSpeedMatchesVehicleTier() throws {
        let stops = [CellPosition(row: 10, column: 10), CellPosition(row: 10, column: 20)]
        let legs: [Int64] = [4_000]
        let standard = BusRoute(id: BusRouteID(rawValue: 1), station: nil, stops: stops, legMetres: legs, service: .every(minutes: 10), buses: 3, vehicle: .standard)
        let coach = BusRoute(id: BusRouteID(rawValue: 2), station: nil, stops: stops, legMetres: legs, service: .every(minutes: 10), buses: 3, vehicle: .coach)
        let mStandard = try XCTUnwrap(BusMotion(standard))
        let mCoach = try XCTUnwrap(BusMotion(coach))
        XCTAssertLessThan(mCoach.oneWay, mStandard.oneWay)
    }
}

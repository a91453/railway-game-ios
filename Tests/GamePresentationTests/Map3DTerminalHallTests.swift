@testable import GameCore
@testable import GamePresentation
import XCTest

/// FUSE-TERMINAL-HALL: studio vaulted terminal hall and commercial flagship
/// station building (assets-2 #819).
final class Map3DTerminalHallTests: XCTestCase {
    func testBothFlagshipModelsDecodeNearAndFarWithExpectedBoundsAndTriangles() throws {
        let domeNear = try XCTUnwrap(Map3DTerminalHall.model(far: false))
        let domeFar = try XCTUnwrap(Map3DTerminalHall.model(far: true))
        XCTAssertEqual(domeNear.triangleCount, 5_396)
        XCTAssertEqual(domeFar.triangleCount, 2_408)
        XCTAssertLessThan(domeFar.triangleCount, domeNear.triangleCount / 2)
        XCTAssertEqual(domeNear.maximum.x - domeNear.minimum.x, 36.0, accuracy: 0.5)
        XCTAssertEqual(domeNear.maximum.y - domeNear.minimum.y, 20.0, accuracy: 0.5)
        XCTAssertEqual(domeNear.maximum.z - domeNear.minimum.z, 15.6, accuracy: 0.4)
        XCTAssertEqual(domeNear.minimum.z, 0.0, accuracy: 0.02)

        let mallNear = try XCTUnwrap(Map3DStationCommercialBuilding.model(far: false))
        let mallFar = try XCTUnwrap(Map3DStationCommercialBuilding.model(far: true))
        XCTAssertEqual(mallNear.triangleCount, 4_720)
        XCTAssertEqual(mallFar.triangleCount, 2_352)
        XCTAssertLessThan(mallFar.triangleCount, mallNear.triangleCount / 2)
        XCTAssertEqual(mallNear.maximum.x - mallNear.minimum.x, 48.0, accuracy: 0.5)
        XCTAssertEqual(mallNear.maximum.y - mallNear.minimum.y, 24.0, accuracy: 0.5)
        XCTAssertEqual(mallNear.maximum.z - mallNear.minimum.z, 34.0, accuracy: 0.5)
        XCTAssertEqual(mallNear.minimum.z, 0.0, accuracy: 0.02)
    }

    func testFlagshipSelectionRules() {
        // Commercial top-tier (.mall) always selects the commercial tower on regional stations.
        XCTAssertEqual(Map3DStationFlagship.building(profile: .regional, tier: 3, commerce: .mall, terminus: false), .commercialBuilding)
        XCTAssertEqual(Map3DStationFlagship.building(profile: .regional, tier: 0, commerce: .mall, terminus: true), .commercialBuilding)

        // Large terminus (tier <= 1, i.e. 3+ platforms) selects the vaulted terminal hall.
        XCTAssertEqual(Map3DStationFlagship.building(profile: .regional, tier: 0, commerce: nil, terminus: true), .terminalHall)
        XCTAssertEqual(Map3DStationFlagship.building(profile: .regional, tier: 1, commerce: .arcade, terminus: true), .terminalHall)

        // Smaller terminus or non-terminus keeps regular generic station.
        XCTAssertNil(Map3DStationFlagship.building(profile: .regional, tier: 2, commerce: nil, terminus: true))
        XCTAssertNil(Map3DStationFlagship.building(profile: .regional, tier: 0, commerce: nil, terminus: false))

        // Halts and landmark profiles are never replaced.
        XCTAssertNil(Map3DStationFlagship.building(profile: .halt, tier: 3, commerce: .mall, terminus: true))
        XCTAssertNil(Map3DStationFlagship.building(profile: .taipei, tier: 0, commerce: .mall, terminus: true))
    }

    func testStationKitBuilderPlacesFlagshipsFacingAwayFromPlatforms() throws {
        let largeRegional = Map3DStationKit.Station(id: "s-term", name: "s-term", system: "game", latitude: 0, longitude: 0,
                                                    lines: [], profile: .regional, tier: 0, seed: 0, planned: false, isLandmark: false)

        var domeKit = StationKitBuilder()
        domeKit.terminus = true
        domeKit.genericHouse(largeRegional, expansion: nil)
        XCTAssertEqual(domeKit.mesh.triangleCount, 5_396)
        let domeBounds = try XCTUnwrap(domeKit.mesh.bounds)
        XCTAssertEqual(domeBounds.min.x, 7.0, accuracy: 0.1)
        XCTAssertEqual(domeBounds.max.y, 15.85, accuracy: 0.4)

        var mallKit = StationKitBuilder()
        mallKit.commerce = .mall
        mallKit.genericHouse(largeRegional, expansion: nil)
        XCTAssertEqual(mallKit.mesh.triangleCount, 4_720)
        let mallBounds = try XCTUnwrap(mallKit.mesh.bounds)
        XCTAssertEqual(mallBounds.min.x, 7.0, accuracy: 0.1)
        XCTAssertEqual(mallBounds.max.y, 34.25, accuracy: 0.5)
    }

    func testTerminusDetectionDistinguishesEndsFromThroughStations() throws {
        let metre = WorldCoordinate.unitsPerMetre
        let world = try newGameLine(through: (0..<3).map { PlanPoint(x: (1_000 + $0 * 1_500) * metre, y: 4_000 * metre) })
        let stations = world.stations.filter { !$0.isDepot }
        XCTAssertEqual(stations.count, 3)
        XCTAssertTrue(Map3DTerminalHall.isTerminus(stations[0].id, in: world))
        XCTAssertFalse(Map3DTerminalHall.isTerminus(stations[1].id, in: world))
        XCTAssertTrue(Map3DTerminalHall.isTerminus(stations[2].id, in: world))
    }
}

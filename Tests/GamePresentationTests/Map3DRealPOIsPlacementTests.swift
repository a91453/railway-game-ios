import GameCore
@testable import GamePresentation
import XCTest

final class Map3DRealPOIsPlacementTests: XCTestCase {
    private typealias Engine = Map3DRealPOIsPlacement
    private typealias Site = RealPOIs.Site

    private func dock(_ kind: RealPOIs.Kind?, isDock: Bool = true, isOpenWater: Bool = false,
                      allowOpenWater: Bool = false, use: Engine.DockUse = .automatic,
                      distance: Double = 0, isSnow: Bool = false) -> Engine.Assembly {
        Engine.dock(isDock: isDock, isOpenWater: isOpenWater, allowOpenWater: allowOpenWater,
                    center: .init(x: 0, z: 0), anchor: Map3DPoint(10, 4, 20),
                    quayHeading: .pi / 2, seawardNormal: Map3DPoint(2, 0, 0), waterLevel: 1,
                    sites: kind.map { [Site(position: .init(x: distance, z: 0), kind: $0)] }, use: use,
                    isSnow: isSnow)
    }

    private func checkMesh(_ result: Engine.Assembly) {
        let mesh = result.mesh
        XCTAssertFalse(mesh.vertices.isEmpty)
        XCTAssertFalse(mesh.indices.isEmpty)
        XCTAssertTrue(mesh.indices.count.isMultiple(of: 3))
        XCTAssertTrue(mesh.indices.allSatisfy { Int($0) < mesh.vertices.count })
        XCTAssertTrue(mesh.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }

    func testMissingOrUnmatchedHarborLeavesSceneEmpty() {
        let empty = Engine.dock(isDock: true, center: .init(x: 0, z: 0), anchor: .zero,
                                quayHeading: 0, seawardNormal: Map3DPoint(0, 0, 1), waterLevel: 0, sites: [])
        for result in [empty, dock(nil), dock(.gasStation), dock(.containerPort, distance: 501),
                       dock(.fishingHarbor, isDock: false), dock(nil, use: .ferry)] {
            XCTAssertTrue(result.placements.isEmpty)
            XCTAssertTrue(result.mesh.vertices.isEmpty)
            XCTAssertTrue(result.mesh.indices.isEmpty)
        }
    }

    func testContainerDockHasCranePierAndStackedContainersOnly() {
        let result = dock(.containerPort, distance: 500)
        checkMesh(result)
        XCTAssertEqual(result.placements.map(\.asset), [
            .pierModule, .gantryCrane, .works(.container40), .works(.container20), .works(.container20)
        ])
        XCTAssertEqual(result.placements.map { $0.origin.y }, [2, 4, 4, 6.6, 6.6])
        XCTAssertEqual(result.placements.first?.heading, 0)
    }

    func testFishingDockAlignsBoatsAtTheirWaterlines() throws {
        let result = dock(.fishingHarbor)
        checkMesh(result)
        XCTAssertEqual(result.placements.map(\.asset), [.pierModule, .offshoreTrawler, .motorDinghy])
        let boat = try XCTUnwrap(result.placements.first { $0.asset == .offshoreTrawler })
        XCTAssertEqual(boat.heading, .pi / 2)
        XCTAssertEqual(boat.origin.y, 0.25)
        XCTAssertEqual(boat.origin.x, 30, accuracy: 0.001)
        XCTAssertEqual(boat.origin.z, 12, accuracy: 0.001)
    }

    func testExplicitDockUsesRequireHarborAndUseDifferentFleet() {
        let ferry = dock(.containerPort, use: .ferry)
        let small = dock(.fishingHarbor, use: .smallBoats)
        checkMesh(ferry)
        checkMesh(small)
        XCTAssertEqual(ferry.placements.map(\.asset), [.pierModule, .workboat])
        XCTAssertEqual(small.placements.map(\.asset), [.pierModule, .motorDinghy, .motorDinghy])
        XCTAssertEqual(small.placements.dropFirst().map { $0.origin.z }, [16, 24])
    }

    func testFerryTerminalAndMarinaPickTheirFleetsAutomatically() {
        let ferry = dock(.ferryTerminal), marina = dock(.marina)
        checkMesh(ferry)
        checkMesh(marina)
        XCTAssertEqual(ferry.placements.map(\.asset), dock(.fishingHarbor, use: .ferry).placements.map(\.asset))
        XCTAssertEqual(ferry.placements.map(\.asset), [.pierModule, .workboat])
        XCTAssertEqual(marina.placements.map(\.asset), [.pierModule, .motorDinghy, .motorDinghy])
        XCTAssertEqual(marina.placements, dock(.fishingHarbor, use: .smallBoats).placements)
        XCTAssertEqual(dock(.ferryTerminal, use: .smallBoats).placements.map(\.asset),
                       [.pierModule, .motorDinghy, .motorDinghy])
    }

    func testFrozenWaterKeepsPierAndCargoButNoBoats() {
        let boats: [Engine.Asset] = [.motorDinghy, .offshoreTrawler, .workboat]
        for kind: RealPOIs.Kind in [.fishingHarbor, .ferryTerminal, .marina] {
            for use: Engine.DockUse in [.automatic, .ferry, .smallBoats] {
                let result = dock(kind, use: use, isSnow: true)
                checkMesh(result)
                XCTAssertEqual(result.placements.map(\.asset), [.pierModule], "\(kind) \(use)")
                XCTAssertFalse(result.placements.contains { boats.contains($0.asset) })
            }
        }
        XCTAssertEqual(dock(.containerPort, isSnow: true).placements, dock(.containerPort).placements)
    }

    func testOpenWaterHarborsNeedOptIn() {
        XCTAssertTrue(dock(.fishingHarbor, isDock: false, isOpenWater: true).placements.isEmpty)
        XCTAssertTrue(dock(.fishingHarbor, isDock: false, allowOpenWater: true).placements.isEmpty)
        let open = dock(.fishingHarbor, isDock: false, isOpenWater: true, allowOpenWater: true)
        checkMesh(open)
        XCTAssertEqual(open.placements, dock(.fishingHarbor).placements)
        XCTAssertEqual(dock(.ferryTerminal, isDock: false, isOpenWater: true, allowOpenWater: true)
            .placements.map(\.asset), [.pierModule, .workboat])
    }

    func testProjectedCampIsDeterministicAndRespectsClearanceAndWater() throws {
        let world = GameWorld.newGame()
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 24, longitudeDegrees: 121))
        let frame = RealWorldFrame(anchor: anchor, bounds: world.bounds)
        let initial = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY,
                                         region: WorldRegion(bounds: world.bounds), world: world)
        let pois = try RealPOIs(data: Data("""
        {"version":1,"pois":[2400000,12100000,3,2400000,12100000,3,2400000,12100000,2]}
        """.utf8))
        var first = initial
        var second = initial
        XCTAssertTrue(first.addRealCampsites(nil, frame: frame, clearOf: []).isEmpty)
        let clusters = first.addRealCampsites(pois, frame: frame, clearOf: [])
        XCTAssertEqual(clusters.count, 1)
        let camp = try XCTUnwrap(clusters.first)
        checkMesh(camp)
        XCTAssertEqual(camp.placements.map(\.asset), [.campDomeTent, .campRidgeTent, .campFirepit, .campTableSet])
        XCTAssertEqual(camp.placements.first?.origin.x, -3)
        XCTAssertEqual(first.closeMeshes[first.key(of: .zero)]?.indices, camp.mesh.indices)
        let repeated = try XCTUnwrap(second.addRealCampsites(pois, frame: frame, clearOf: []).first)
        XCTAssertEqual(repeated.placements, camp.placements)
        XCTAssertEqual(repeated.mesh.vertices, camp.mesh.vertices)
        XCTAssertEqual(repeated.mesh.indices, camp.mesh.indices)

        var blocked = initial
        let cell = initial.chunk(of: Map3DPoint(5, 0, 5))
        XCTAssertTrue(blocked.addRealCampsites(pois, frame: frame, clearOf: [cell]).isEmpty)
        let key = Map3DScene.ChunkKey(column: initial.gridCell(2, origin: initial.originX),
                                      row: initial.gridCell(2, origin: initial.originY))
        let ring: [Map3DBaseMap.Point] = [.init(x: 1, z: 1), .init(x: 3, z: 1),
                                         .init(x: 3, z: 3), .init(x: 1, z: 3)]
        blocked.state.baseMap.waterCells[key] = [[ring]]
        XCTAssertTrue(blocked.addRealCampsites(pois, frame: frame, clearOf: []).isEmpty)
        XCTAssertTrue(blocked.closeMeshes.isEmpty)
    }

    func testRotatedGasAndCivicReplacementsExcludeCamps() {
        let gas = Site(position: .init(x: 0, z: 24), kind: .gasStation)
        let hall = Site(position: .init(x: 100, z: 24), kind: .townHall)
        let buildings = [0, 1].map { id in
            RealPOIFootprintCandidate(id: id, centerX: Double(id * 100), centerZ: 0,
                                      length: 50, width: 6, area: 300, axisAngle: .pi / 2)
        }
        let harbors = [RealPOIs.Kind.ferryTerminal, .marina, .fishingHarbor, .containerPort].map {
            Site(position: .init(x: 0, z: 24), kind: $0)
        }
        let plan = Engine.footprintPlan(sites: harbors + [gas, hall, Site(position: .init(x: 200, z: 0), kind: .campsite)],
                                        buildings: buildings)
        XCTAssertEqual(plan.count, 2)
        XCTAssertEqual(plan[gas], .replaceFootprint(buildingID: 0, position: .init(x: 0, z: 0), headingRadians: .pi / 2))
        XCTAssertEqual(plan[hall], .replaceFootprint(buildingID: 1, position: .init(x: 100, z: 0), headingRadians: .pi / 2))
    }
}

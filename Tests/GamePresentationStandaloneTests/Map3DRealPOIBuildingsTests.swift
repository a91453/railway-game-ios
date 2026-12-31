import XCTest
@testable import GamePresentation

final class Map3DRealPOIBuildingsTests: XCTestCase {
    private typealias Engine = Map3DRealPOIBuildings
    private typealias Lot = Engine.FootprintInput

    private func lot(_ x: Double, yaw: Double = 0, protected: Bool = false) -> Lot {
        Lot(center: .init(x: x, z: 0), width: 50, depth: 12, yaw: yaw,
            height: 10, groundY: 7, isProtectedLandmark: protected)
    }

    private func data(_ triples: [Int]) throws -> RealPOIs {
        try RealPOIs(data: Data("{\"version\":1,\"pois\":\(triples)}".utf8))
    }

    private func project(_ poi: RealPOIs.POI) -> Engine.Position? {
        .init(x: poi.longitude * 1e5, z: poi.latitude * 1e5)
    }

    func testMissingEmptyAndUnrelatedSitesLeaveProceduralLotsAlone() throws {
        for pois: RealPOIs? in [nil, try data([]), try data([0,0,0, 0,0,1, 0,0,3, 0,0,9, 0,0,10])] {
            let result = Engine.replace(footprints: [lot(0)], pois: pois, project: project)
            XCTAssertTrue(result.placements.isEmpty)
            XCTAssertTrue(result.replacedFootprintIndices.isEmpty)
            XCTAssertTrue(result.mesh.vertices.isEmpty)
            XCTAssertTrue(result.mesh.isEmpty)
        }
    }

    func testRotatedCanopyUsesKitAxesAndGround() throws {
        // Without rotation this site would be 17 metres outside the lot.
        let result = Engine.replace(footprints: [lot(12, yaw: .pi / 2)],
                                    pois: try data([23,12,2]), project: project)
        XCTAssertEqual(result.replacedFootprintIndices, [0])
        let p = try XCTUnwrap(result.placements.first)
        let model = try XCTUnwrap(Map3DCommercialWave2.model(.gasStation, far: false))
        XCTAssertEqual(p.modelName, model.name)
        XCTAssertEqual(p.yaw, .pi / 2)
        XCTAssertTrue((0.75...1.25).contains(p.scale))
        let mesh = result.mesh
        XCTAssertFalse(mesh.isEmpty)
        XCTAssertEqual(mesh.triangleCount, model.triangleCount)
        XCTAssertTrue(mesh.indices.allSatisfy { Int($0) < mesh.vertices.count })
        XCTAssertEqual(try XCTUnwrap(mesh.vertices.map(\.y).min()), 7, accuracy: 0.001)
        let mid = (model.minimum + model.maximum) * 0.5
        for (v, source) in zip(mesh.vertices, model.vertices) {
            XCTAssertEqual(v.x, 12 + (source.y - mid.y) * p.scale, accuracy: 0.001)
            XCTAssertEqual(v.z, (source.x - mid.x) * p.scale, accuracy: 0.001)
            XCTAssertEqual(v.y, 7 + source.z * p.scale - model.minimum.z * p.scale, accuracy: 0.001)
            XCTAssertEqual(v.color, source.color)
        }
    }

    func testAllCivicModelsAndGasAreStableAcrossBatches() throws {
        let lots = (0..<6).map { lot(Double($0 * 60)) }
        let pois = try data([0,0,2, 0,60,4, 0,120,5, 0,180,6, 0,240,7, 0,300,8])
        let first = Engine.replace(footprints: lots, pois: pois, project: project)
        XCTAssertEqual(first.placements.compactMap(\.footprintIndex), Array(0..<6))
        XCTAssertEqual(first.placements.map(\.modelName), [
            Map3DCommercialKit.Part.gasStation.id, Map3DCivicKit.Part.fireStation.id,
            Map3DCivicKit.Part.policePost.id, Map3DCivicKit.Part.postOffice.id,
            Map3DCivicKit.Part.library.id, try XCTUnwrap(Map3DCivicWave2.municipalHall).name
        ])
        let second = Engine.replace(footprints: lots, pois: pois, project: project)
        XCTAssertEqual(first.placements, second.placements)
        XCTAssertEqual(first.mesh.vertices, second.mesh.vertices)
        XCTAssertEqual(first.mesh.indices, second.mesh.indices)
    }

    func testClosestClaimWinsInBothDirections() throws {
        let one = Engine.replace(footprints: [lot(30), lot(0)], pois: try data([0,1,2]), project: project)
        XCTAssertEqual(one.replacedFootprintIndices, [1])
        XCTAssertEqual(one.placements.count, 1)
        let two = Engine.replace(footprints: [lot(0)], pois: try data([0,-8,7, 0,1,2]),
                                 project: project, standaloneGroundY: { _ in 0 })
        XCTAssertEqual(two.placements.map(\.site.kind), [.gasStation])
        XCTAssertEqual(two.replacedFootprintIndices, [0])
    }

    func testStandaloneNeedsOptInClearanceAndGround() throws {
        let pois = try data([0,0,2, 0,100,2, 0,200,7, 0,300,2])
        let lots = [lot(0, protected: true)]
        XCTAssertTrue(Engine.replace(footprints: lots, pois: pois, project: project).mesh.isEmpty)
        let result = Engine.replace(footprints: lots, pois: pois, project: project,
                                    standaloneGroundY: { $0.x < 250 ? 4 : nil })
        XCTAssertTrue(result.replacedFootprintIndices.isEmpty)
        XCTAssertEqual(result.placements.map(\.center), [.init(x: 100, z: 0)])
        XCTAssertEqual(result.mesh.vertices.map(\.y).min(), 4)
    }

    func testStandaloneStationNeverStandsOnWater() throws {
        // A fuel barge in a typhoon shelter: dry ground height is not enough.
        let pois = try data([0,0,2, 0,100,2])
        let ground: (Engine.Position) -> Double? = { _ in 3 }
        let wet = Engine.replace(footprints: [], pois: pois, project: project,
                                 standaloneGroundY: ground, isWater: { _ in true })
        XCTAssertTrue(wet.placements.isEmpty)
        XCTAssertTrue(wet.mesh.isEmpty)
        let dry = Engine.replace(footprints: [], pois: pois, project: project,
                                 standaloneGroundY: ground, isWater: { _ in false })
        XCTAssertEqual(dry.placements.map(\.center), [.init(x: 0, z: 0), .init(x: 100, z: 0)])
        XCTAssertEqual(dry.placements, Engine.replace(footprints: [], pois: pois, project: project,
                                                      standaloneGroundY: ground).placements)
        let shore = Engine.replace(footprints: [], pois: pois, project: project,
                                   standaloneGroundY: ground, isWater: { $0.x < 50 })
        XCTAssertEqual(shore.placements.map(\.center), [.init(x: 100, z: 0)])
        XCTAssertNil(shore.placements.first?.footprintIndex)
        // Footprint replacement stays on its land lot.
        let onLot = Engine.replace(footprints: [lot(0)], pois: try data([0,0,2]), project: project,
                                 isWater: { _ in true })
        XCTAssertEqual(onLot.replacedFootprintIndices, [0])
    }
}

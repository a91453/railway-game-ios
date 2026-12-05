import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1181 (`TRAIN-SIM-TREES-PACK` + kei car / water duck from `TRAIN-SIM-PROPS-WATER-KCAR`):
/// verifies geometry, vertex-colour quantization bands, LOD swapping, regional placement
/// and snow coverage for the 16 species trees/shrubs, `prop-duck` and `life-keiCar`.
final class Map3DRailCTreesTests: XCTestCase {
    private struct Corner: Hashable {
        let x: UInt32, y: UInt32, z: UInt32
        init(_ p: Map3DPoint) { (x, y, z) = (p.x.bitPattern, p.y.bitPattern, p.z.bitPattern) }
    }

    private func signedVolume(_ model: Map3DModelPack.Model) -> Float {
        stride(from: 0, to: model.vertices.count, by: 3).reduce(Float(0)) { sum, start in
            let p0 = model.vertices[start].position
            let p1 = model.vertices[start + 1].position
            let p2 = model.vertices[start + 2].position
            return sum + p0.dot(p1.cross(p2)) / 6
        }
    }

    private func unmatchedEdgeCount(_ model: Map3DModelPack.Model) -> Int {
        var counts: [Set<Corner>: Int] = [:]
        for start in stride(from: 0, to: model.vertices.count, by: 3) {
            let tri = (0..<3).map { Corner(model.vertices[start + $0].position) }
            for k in 0..<3 {
                counts[[tri[k], tri[(k + 1) % 3]], default: 0] += 1
            }
        }
        return counts.values.filter { $0 == 1 }.count
    }

    func testEveryTreeShrubDuckAndKeiCarDecodesWithExpectedSizeAndTopology() {
        let expectedTriangles: [Map3DRailCTrees.Unit: Int] = [
            .sakura: 74, .sakuraFar: 6,
            .icho: 74, .ichoFar: 6,
            .keyaki: 86, .keyakiFar: 6,
            .kusu: 82, .kusuFar: 6,
            .cedar: 90, .cedarFar: 4,
            .pine: 66, .pineFar: 6,
            .shrub: 20, .shrubFar: 6,
            .shrubBank: 20, .shrubBankFar: 6,
        ]
        for unit in Map3DRailCTrees.Unit.allCases {
            let model = Map3DRailCTrees.model(unit)
            XCTAssertEqual(model.name, unit.rawValue)
            XCTAssertEqual(model.triangleCount, expectedTriangles[unit], "\(unit)")
            if unit.isFar {
                XCTAssertTrue(model.vertices.allSatisfy { ($0.color >> 24) == 0 }, "\(unit): far LOD should be 100% instance tinted")
            } else {
                XCTAssertTrue(model.vertices.contains { ($0.color >> 24) == 0 }, "\(unit): near foliage should carry base tint slot")
                if !unit.isShrub {
                    XCTAssertTrue(model.vertices.contains { ($0.color >> 24) == 0xFF }, "\(unit): tree trunk should keep opaque bark")
                }
            }
        }

        let duck = Map3DWaterDuck.model()
        XCTAssertEqual(duck.name, Map3DWaterDuck.modelName)
        XCTAssertEqual(duck.triangleCount, 180)
        XCTAssertEqual(unmatchedEdgeCount(duck), 0)
        XCTAssertGreaterThan(signedVolume(duck), 0.005)
        XCTAssertEqual(duck.maximum.x - duck.minimum.x, 0.535, accuracy: 0.02)
        XCTAssertTrue(duck.vertices.contains { ($0.color >> 24) < 0xFF })

        let kei = Map3DJapanCars.model()
        XCTAssertEqual(kei.name, Map3DStreetModel.keiCar.modelName)
        XCTAssertEqual(kei.triangleCount, 214)
        XCTAssertGreaterThan(signedVolume(kei), 5.0)
        XCTAssertEqual(kei.minimum.z, 0, accuracy: 0.01)
        XCTAssertEqual(kei.maximum.x - kei.minimum.x, Map3DJapanCars.size.length, accuracy: 0.02)
        XCTAssertEqual(kei.maximum.y - kei.minimum.y, Map3DJapanCars.size.width, accuracy: 0.02)
        XCTAssertEqual(kei.maximum.z - kei.minimum.z, Map3DJapanCars.size.height, accuracy: 0.02)
        let lamps = kei.vertices.filter { $0.layer == Map3DVertex.glowing }
        XCTAssertFalse(lamps.isEmpty)
        XCTAssertTrue(lamps.contains { $0.x > 1.3 && $0.color == Map3DStreetModel.headlamp })
        XCTAssertTrue(lamps.contains { $0.x < -1.3 && $0.color == Map3DStreetModel.tailLamp })
        XCTAssertTrue(kei.vertices.contains { ($0.color >> 24) == 0 && $0.z > 0.3 })
    }

    func testPropLODSwapsTreesAndShrubsAndSavingLeavesShrubsAndDucksOut() throws {
        let pack = Map3DModelPack.standard
        let lod = Map3DPropLOD.Table(pack: pack)

        for unit in Map3DRailCTrees.Unit.allCases {
            guard let near = unit.far else { continue }
            let nearIndex = try XCTUnwrap(pack.index(of: unit.rawValue))
            let farIndex = try XCTUnwrap(pack.index(of: near.rawValue))
            if unit.isShrub {
                XCTAssertEqual(lod.tier(of: nearIndex), .small)
                XCTAssertEqual(lod.drawn(model: nearIndex, chunkDistance: 100), nearIndex)
                XCTAssertEqual(lod.drawn(model: nearIndex, chunkDistance: 300), farIndex)
                XCTAssertNil(lod.drawn(model: nearIndex, chunkDistance: 500))
            } else {
                XCTAssertEqual(lod.tier(of: nearIndex), .tall)
                XCTAssertEqual(lod.tier(of: farIndex), .tall)
                XCTAssertEqual(lod.drawn(model: nearIndex, chunkDistance: 100), nearIndex)
                XCTAssertEqual(lod.drawn(model: nearIndex, chunkDistance: 500), farIndex)
                XCTAssertEqual(lod.drawn(model: nearIndex, chunkDistance: 2_500), farIndex)
            }
        }

        let duckIndex = try XCTUnwrap(pack.index(of: Map3DWaterDuck.modelName))
        XCTAssertEqual(lod.tier(of: duckIndex), .small)
        XCTAssertEqual(lod.drawn(model: duckIndex, chunkDistance: 200), duckIndex)
        XCTAssertNil(lod.drawn(model: duckIndex, chunkDistance: 500))

        let savedOmitted = Map3DProp.modelsLeftOut(.saving, in: pack)
        XCTAssertTrue(savedOmitted.contains(duckIndex))
        for shrub in Map3DRailCTrees.shrubUnits {
            XCTAssertTrue(savedOmitted.contains(try XCTUnwrap(pack.index(of: shrub.rawValue))))
        }
        for tree in Map3DRailCTrees.treeUnits {
            XCTAssertFalse(savedOmitted.contains(try XCTUnwrap(pack.index(of: tree.rawValue))))
        }
    }

    func testSpeciesSelectionKeiCarTrafficAndSnowCoverage() throws {
        // Japan street species include sakura, icho, keyaki, kusu and pine.
        let japanSamples = (0..<100).compactMap { Map3DRailCTrees.streetSpecies(region: .japan, random: Float($0) / 100) }
        for expected: Map3DRailCTrees.Unit in [.sakura, .icho, .keyaki, .kusu, .pine] {
            XCTAssertTrue(japanSamples.contains(expected))
        }
        // Taiwan retains about half prop-tree alongside camphor/zelkova/sakura.
        let taiwanRaw = (0..<100).map { Map3DRailCTrees.streetSpecies(region: .taiwan, random: Float($0) / 100) }
        XCTAssertEqual(taiwanRaw.filter { $0 == nil }.count, 50)
        // Snow forests avoid pink cherry blossoms.
        let snowSamples = (0..<100).compactMap { Map3DRailCTrees.forestBroadleafSpecies(region: .finland, snow: true, random: Float($0) / 100) }
        XCTAssertFalse(snowSamples.contains(.sakura))

        // Japan traffic mixes ~35% kei cars; Taiwan/Finland/HK none.
        let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(2_000, 0, 0)]))
        func vehicles(_ region: Map3DStreetRegion, scooters: Bool) -> [Map3DStreetLife.Vehicle] {
            (Int32(0)..<10).flatMap { seed in
                let lane = Map3DStreetLife.Lane(path: path, half: 5, twoWay: true, speed: 11, perHundred: 6, scooters: scooters, seed: (seed &* 71, 5))
                return (0..<100).map { Map3DStreetLife.vehicle($0, of: 100, lane: lane, direction: 1, spacing: 20, buses: false, besides: false, region: region) }
            }
        }
        let japanCars = vehicles(.japan, scooters: true).filter { !$0.model.isScooter && !$0.model.isBus }
        let keiShare = Float(japanCars.filter { $0.model == .keiCar }.count) / Float(japanCars.count)
        XCTAssertEqual(keiShare, 0.35, accuracy: 0.08)
        for other: Map3DStreetRegion in [.taiwan, .finland, .hongKong] {
            XCTAssertFalse(vehicles(other, scooters: true).contains { $0.model == .keiCar })
        }

        // Snow shares register all 16 near + far tree/shrub models.
        let catalog = Map3DModelCatalog.standard
        for unit in Map3DRailCTrees.Unit.allCases {
            let index = try XCTUnwrap(catalog.index(of: unit.rawValue))
            let expected = unit.isShrub ? Map3DSnowTrees.bushShare
                : unit.isConifer ? Map3DSnowTrees.coniferShare : Map3DSnowTrees.broadleafShare
            XCTAssertEqual(Map3DSnowTrees.shares[index], expected)
        }
    }

    func testWaterDucksFloatOnTemperateLakesAndSkipSnowyRegions() throws {
        let fukuokaAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 33.59, longitudeDegrees: 130.40))
        let fukuoka = GameWorld.newGame(anchor: fukuokaAnchor)
        let lakeRing: [Map3DBaseMap.Point] = [
            Map3DBaseMap.Point(x: 10, z: 10), Map3DBaseMap.Point(x: 190, z: 10),
            Map3DBaseMap.Point(x: 190, z: 190), Map3DBaseMap.Point(x: 10, z: 190),
        ]
        let lakeArea = Map3DBaseMap.Area(
            cover: .water,
            rings: [lakeRing],
            bounds: Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 256, maxZ: 256),
            isSea: false,
            isLake: true
        )
        let baseMap = Map3DBaseMap(areas: [lakeArea], roads: [], waterways: [])
        let frame = try XCTUnwrap(RealWorldFrame(world: fukuoka))
        let region = WorldRegion(minX: frame.middleX - 512, minY: frame.middleY - 512,
                                 maxX: frame.middleX + 512, maxY: frame.middleY + 512)
        var builder = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: fukuoka)
        _ = builder.addBaseMap(baseMap)
        builder.addWaterDucks(clearOf: [])
        let duckIndex = try XCTUnwrap(Map3DModelCatalog.standard.index(of: Map3DWaterDuck.modelName))
        let placed = builder.props.values.flatMap { $0 }.filter { $0.model == duckIndex }
        XCTAssertFalse(placed.isEmpty)
        for duck in placed {
            let pt = Map3DPoint(duck.transform[12], 0, duck.transform[14])
            XCTAssertTrue(builder.isInside(pt, builder.state.baseMap.lakeCells))
        }

        // Under snow (>= 60° N), no ducks are placed.
        let arcticAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 66.5, longitudeDegrees: 25.7))
        let arctic = GameWorld.newGame(anchor: arcticAnchor)
        var snowBuilder = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: arctic)
        _ = snowBuilder.addBaseMap(baseMap)
        snowBuilder.addWaterDucks(clearOf: [])
        let snowDucks = snowBuilder.props.values.flatMap { $0 }.filter { $0.model == duckIndex }
        XCTAssertTrue(snowDucks.isEmpty)
    }
}

import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1202 (NATURE-WATERFOWL-GLB): verifies the three calm-water
/// waterfowl meshes (`prop-duck`, `prop-swan`, `prop-swanling`), their
/// `Map3DPalette` compliance, LOD/saving registration, lake/pond/dock
/// placement rules, shoreline/road/ferry clearance, snow/ice exclusion, and
/// determinism.
final class Map3DWaterfowlTests: XCTestCase {
    // MARK: - Geometry & Palette

    func testMeshesTriangleCountsAndZeroDegenerateFaces() throws {
        let expected: [(unit: Map3DWaterfowl.Unit, triangles: Int)] = [
            (.duck, 208),
            (.swan, 316),
            (.swanling, 232),
        ]
        let pack = Map3DModelPack.standard
        let catalog = Map3DModelCatalog.standard

        for (unit, triangles) in expected {
            let model = Map3DWaterfowl.model(unit)
            XCTAssertEqual(model.name, unit.modelName)
            XCTAssertEqual(model.triangleCount, triangles, "\(unit.modelName) must keep exact triangle count with 0 dropped faces")
            XCTAssertEqual(model.vertices.count, triangles * 3)

            // Every triangle must be non-degenerate with unit outward normal.
            for start in stride(from: 0, to: model.vertices.count, by: 3) {
                let a = model.vertices[start]
                let b = model.vertices[start + 1]
                let c = model.vertices[start + 2]
                let cross = (b.position - a.position).cross(c.position - a.position)
                XCTAssertGreaterThan(cross.length, 1e-6, "\(unit.modelName) degenerate triangle at \(start / 3)")
                for v in [a, b, c] {
                    let nLen = Map3DPoint(v.nx, v.ny, v.nz).length
                    XCTAssertEqual(nLen, 1, accuracy: 1e-3, "\(unit.modelName) non-unit normal")
                }
            }

            let packIdx = try XCTUnwrap(pack.index(of: unit.modelName), "\(unit.modelName) missing from standard pack")
            XCTAssertEqual(catalog.index(of: unit.modelName), packIdx)
            XCTAssertEqual(pack.models[packIdx].triangleCount, triangles)
        }
    }

    func testBoundingBoxesWaterlineAndSymmetry() {
        let specs: [(unit: Map3DWaterfowl.Unit, length: Float, width: Float, height: Float)] = [
            (.duck, 0.90, 0.46, 0.49),
            (.swan, 1.57, 0.68, 1.13),
            (.swanling, 0.82, 0.40, 0.56),
        ]
        for spec in specs {
            let m = Map3DWaterfowl.model(spec.unit)
            let length = m.maximum.x - m.minimum.x
            let width = m.maximum.y - m.minimum.y
            let height = m.maximum.z - m.minimum.z
            XCTAssertEqual(length, spec.length, accuracy: 0.02, "\(spec.unit) length")
            XCTAssertEqual(width, spec.width, accuracy: 0.02, "\(spec.unit) width")
            XCTAssertEqual(height, spec.height, accuracy: 0.02, "\(spec.unit) height")
            XCTAssertEqual(m.minimum.z, 0, accuracy: 1e-4, "\(spec.unit) belly must rest flush on z = 0")
            XCTAssertLessThan(abs(m.minimum.y + m.maximum.y), 0.01, "\(spec.unit) must be symmetric about y = 0")
            XCTAssertLessThan(abs(m.minimum.x + m.maximum.x), 0.03, "\(spec.unit) footprint should be centered near origin")

            // Belly faces at z = 0 must face downward so back-face culling avoids z-fighting from above.
            var flatBottomFaces = 0
            for start in stride(from: 0, to: m.vertices.count, by: 3) {
                let tri = [m.vertices[start], m.vertices[start + 1], m.vertices[start + 2]]
                if tri.allSatisfy({ abs($0.z) < 1e-4 }) {
                    flatBottomFaces += 1
                    XCTAssertLessThan(tri[0].nz, -0.99, "\(spec.unit) belly face at z = 0 must point downward")
                }
            }
            XCTAssertGreaterThanOrEqual(flatBottomFaces, 4, "\(spec.unit) should have a flat waterline belly")
        }
    }

    func testPaletteSlotsMatchSpecificationExactly() {
        let expected: [(Map3DWaterfowl.Unit, Set<UInt32>)] = [
            (.duck, [
                Map3DPalette.cityRoofs[3].color,
                Map3DPalette.crates[4],
                Map3DPalette.heritageBrick,
                Map3DPalette.concrete,
                Map3DPalette.tinRoofs[4],
                Map3DPalette.trunk,
                Map3DPalette.mtrCharcoal,
                Map3DPalette.taipeiTempleRidgeGold,
            ]),
            (.swan, [
                Map3DPalette.crates[4],
                Map3DPalette.mtrPearl,
                Map3DPalette.stone,
                Map3DPalette.taipeiTempleColumnDeep,
                Map3DPalette.cityRoofs[2].color,
            ]),
            (.swanling, [
                Map3DPalette.cityConcreteWalls[3],
                Map3DPalette.tinRoofs[4],
                Map3DPalette.taipeiTempleOpeningWarm,
                Map3DPalette.mtrCharcoal,
            ]),
        ]
        for (unit, slots) in expected {
            let model = Map3DWaterfowl.model(unit)
            let used = Set(model.vertices.map(\.color))
            XCTAssertEqual(used, slots, "\(unit.modelName) colours must match Map3DPalette slots exactly")
            XCTAssertTrue(used.allSatisfy { ($0 >> 24) == 0xFF }, "\(unit.modelName) colours must be opaque")
        }
    }

    func testSavingQualityAndLODTierRegistration() throws {
        let pack = Map3DModelPack.standard
        let leftOutSaving = Map3DProp.modelsLeftOut(.saving, in: pack)
        let leftOutAutomatic = Map3DProp.modelsLeftOut(.automatic, in: pack)
        let lod = Map3DPropLOD.Table(pack: pack)

        for unit in Map3DWaterfowl.Unit.allCases {
            let index = try XCTUnwrap(pack.index(of: unit.modelName))
            XCTAssertTrue(leftOutSaving.contains(index), "\(unit.modelName) should be skipped in saving quality")
            XCTAssertFalse(leftOutAutomatic.contains(index))
            XCTAssertEqual(lod.tier(of: index), .small, "\(unit.modelName) should use small prop LOD tier")
            XCTAssertTrue(lod.draws(model: index, chunkDistance: 200))
            XCTAssertFalse(lod.draws(model: index, chunkDistance: 500))
        }
    }

    // MARK: - Placement Rules

    private func rectRing(minX: Double, minZ: Double, maxX: Double, maxZ: Double) -> [Map3DBaseMap.Point] {
        [
            Map3DBaseMap.Point(x: minX, z: minZ),
            Map3DBaseMap.Point(x: maxX, z: minZ),
            Map3DBaseMap.Point(x: maxX, z: maxZ),
            Map3DBaseMap.Point(x: minX, z: maxZ),
        ]
    }

    private func makeBuilder(world: GameWorld, halfSpanMetres: Double = 600,
                             originOffsetMetres: (x: Double, z: Double) = (0, 0)) -> Map3DScene.Builder {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let originX = originOffsetMetres.x * metre
        let originY = originOffsetMetres.z * metre
        let span = halfSpanMetres * metre
        let region = WorldRegion(minX: originX - span, minY: originY - span, maxX: originX + span, maxY: originY + span)
        var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: nil)
        builder.addGround(water: false, lots: CitySkyline(world: world), clearOf: [])
        return builder
    }

    private func waterfowlInstances(in builder: Map3DScene.Builder) -> [(model: Map3DWaterfowl.Unit, instance: Map3DInstance)] {
        let byIndex: [Int: Map3DWaterfowl.Unit] = Dictionary(uniqueKeysWithValues: Map3DWaterfowl.Unit.allCases.compactMap { unit in
            Map3DModelCatalog.standard.index(of: unit.modelName).map { ($0, unit) }
        })
        var out: [(Map3DWaterfowl.Unit, Map3DInstance)] = []
        for instances in builder.props.values {
            for instance in instances {
                if let unit = byIndex[instance.model] {
                    out.append((unit, instance))
                }
            }
        }
        return out
    }

    func testLargeLakePlacesDucksAndSwanFamiliesClearOfShoreIslandAndRoads() throws {
        let taipei = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.033, longitudeDegrees: 121.565))
        let world = GameWorld.newGame(anchor: taipei)
        var builder = makeBuilder(world: world, halfSpanMetres: 650)

        let bounds = Map3DBaseMap.Bounds(minX: -650, minZ: -650, maxX: 650, maxZ: 650)
        // Large calm lake [-480, 480] × [-480, 480] with a central island [-80, 80] × [-80, 80].
        let lakeOuter = rectRing(minX: -480, minZ: -480, maxX: 480, maxZ: 480)
        let islandHole = rectRing(minX: -80, minZ: -80, maxX: 80, maxZ: 80).reversed()
        let lake = Map3DBaseMap.Area(cover: .water, rings: [lakeOuter, Array(islandHole)], bounds: bounds, isSea: false, isLake: true)

        // Separate open ocean strip that must receive zero waterfowl.
        let ocean = Map3DBaseMap.Area(cover: .water, rings: [rectRing(minX: 500, minZ: -400, maxX: 640, maxZ: 400)], bounds: bounds, isSea: true, isLake: false)

        // Bridge road cutting across the southern lake at z = 220 (half-width 4.5 m + sidewalk 3 m = 7.5 m).
        let road = Map3DBaseMap.Road(
            kind: .primary,
            isRamp: false,
            points: [Map3DBaseMap.Point(x: -500, z: 220), Map3DBaseMap.Point(x: 500, z: 220)],
            bounds: bounds,
            bridgeLevel: 1
        )

        _ = builder.addBaseMap(Map3DBaseMap(areas: [lake, ocean], roads: [road]))
        builder.addWaterfowl(clearOf: [])

        let placed = waterfowlInstances(in: builder)
        let ducks = placed.filter { $0.model == .duck }
        let swans = placed.filter { $0.model == .swan }
        let swanlings = placed.filter { $0.model == .swanling }

        XCTAssertFalse(ducks.isEmpty, "large calm lake should contain mallard ducks")
        XCTAssertFalse(swans.isEmpty, "large calm lake should contain adult mute swans")
        XCTAssertFalse(swanlings.isEmpty, "large calm lake should contain trailing swanlings")

        let waterLift = Map3DScene.Builder.lift(of: .water)
        let roadHalf: Float = Map3DBaseMap.RoadKind.primary.width(ramp: false) / 2 + Map3DScene.Builder.sidewalk(of: .primary)

        for (unit, inst) in placed {
            let x = inst.transform[12]
            let y = inst.transform[13]
            let z = inst.transform[14]
            let margin = unit == .duck ? Map3DWaterfowl.duckShoreMargin : Map3DWaterfowl.swanShoreMargin

            // Strictly inside lake outer boundary with full shore margin (none in ocean or on land).
            XCTAssertGreaterThanOrEqual(x, -480 + margin - 0.05, "\(unit) clipped west shore")
            XCTAssertLessThanOrEqual(x, 480 - margin + 0.05, "\(unit) clipped east shore")
            XCTAssertGreaterThanOrEqual(z, -480 + margin - 0.05, "\(unit) clipped north shore")
            XCTAssertLessThanOrEqual(z, 480 - margin + 0.05, "\(unit) clipped south shore")

            // Outside the central island hole with full shore margin.
            let outsideIsland = abs(x) >= 80 + margin - 0.05 || abs(z) >= 80 + margin - 0.05
            XCTAssertTrue(outsideIsland, "\(unit) at (\(x), \(z)) clipped central island")

            // Clear of the road/bridge corridor.
            XCTAssertGreaterThanOrEqual(abs(z - 220), roadHalf + Map3DWaterfowl.roadClearance - 0.05, "\(unit) too close to road bridge")

            // Flush on water surface y = drawnGround + waterLift.
            let expectedY = builder.drawnGround(x: x, z: z) + waterLift
            XCTAssertEqual(y, expectedY, accuracy: 1e-4, "\(unit) must rest flush on water surface")

            // Upright orientation (+z in model maps to +y in scene).
            XCTAssertGreaterThan(inst.transform[9], 0.85, "\(unit) must stand upright")
        }

        // Per-chunk cap respected.
        let waterfowlModelIDs = Set(Map3DWaterfowl.Unit.allCases.compactMap { Map3DModelCatalog.standard.index(of: $0.modelName) })
        for (chunk, props) in builder.props {
            let count = props.filter { waterfowlModelIDs.contains($0.model) }.count
            XCTAssertLessThanOrEqual(count, Map3DWaterfowl.maxInstancesPerChunk, "chunk \(chunk) exceeded waterfowl cap")
        }
    }

    func testFrozenNorthernMapPlacesZeroWaterfowl() throws {
        let rovaniemi = try XCTUnwrap(GeoAnchor(latitudeDegrees: 66.5039, longitudeDegrees: 25.7294))
        let world = GameWorld.newGame(anchor: rovaniemi)
        var builder = makeBuilder(world: world, halfSpanMetres: 500)
        XCTAssertTrue(builder.look.snow, "Rovaniemi anchor must be under snow")

        let bounds = Map3DBaseMap.Bounds(minX: -500, minZ: -500, maxX: 500, maxZ: 500)
        let lake = Map3DBaseMap.Area(cover: .water, rings: [rectRing(minX: -400, minZ: -400, maxX: 400, maxZ: 400)], bounds: bounds, isSea: false, isLake: true)
        _ = builder.addBaseMap(Map3DBaseMap(areas: [lake]))
        builder.addWaterfowl(clearOf: [])

        XCTAssertTrue(waterfowlInstances(in: builder).isEmpty, "no swimming waterfowl may be placed on frozen ice")
    }

    func testShelteredDockPlacesOnlyDucksClearOfFerryRoute() throws {
        var world = try makeWorld(width: 32 * Land.cellLength, height: 32 * Land.cellLength, balance: Money(10_000_000_000))
        try world.setWater((10...20).flatMap { row in (8...24).map { CellPosition(row: row, column: $0) } })
        let pierA = CellPosition(row: 15, column: 7)
        let pierB = CellPosition(row: 15, column: 25)
        let route = try world.createFerryRoute(piers: [pierA, pierB], service: .every(minutes: 15), boats: 1)

        let cellMetres = Double(Land.cellLength) / Double(WorldCoordinate.unitsPerMetre)
        var builder = makeBuilder(world: world, halfSpanMetres: 600, originOffsetMetres: (16 * cellMetres, 16 * cellMetres))
        let bounds = Map3DBaseMap.Bounds(minX: -600, minZ: -600, maxX: 600, maxZ: 600)
        let dock = Map3DBaseMap.Area(cover: .water, rings: [rectRing(minX: -480, minZ: -480, maxX: 480, maxZ: 480)], bounds: bounds, isSea: false, isLake: false, isDock: true)
        _ = builder.addBaseMap(Map3DBaseMap(areas: [dock]))
        builder.addWaterfowl(clearOf: [])

        let placed = waterfowlInstances(in: builder)
        XCTAssertFalse(placed.isEmpty, "sheltered inner harbor dock should host small mallard duck flocks")
        XCTAssertTrue(placed.allSatisfy { $0.model == Map3DWaterfowl.Unit.duck }, "harbor docks should host ducks only, not swans")

        let segA = builder.point(x: Double(route.piers[0].middle.x), y: Double(route.piers[0].middle.y), height: 0)
        let segB = builder.point(x: Double(route.piers[1].middle.x), y: Double(route.piers[1].middle.y), height: 0)
        for (_, inst) in placed {
            let d = Map3DWaterfowl.distanceToSegment(x: inst.transform[12], z: inst.transform[14], a: segA, b: segB)
            XCTAssertGreaterThanOrEqual(d, Map3DWaterfowl.ferryClearance - 0.05, "waterfowl must stay clear of ferry lanes")
        }
    }

    func testPlacementIsDeterministicAcrossRuns() throws {
        let fukuoka = try XCTUnwrap(GeoAnchor(latitudeDegrees: 33.5902, longitudeDegrees: 130.4017))
        let world = GameWorld.newGame(anchor: fukuoka)
        let bounds = Map3DBaseMap.Bounds(minX: -400, minZ: -400, maxX: 400, maxZ: 400)
        let lake = Map3DBaseMap.Area(cover: .water, rings: [rectRing(minX: -320, minZ: -320, maxX: 320, maxZ: 320)], bounds: bounds, isSea: false, isLake: true)

        func run() -> [Map3DInstance] {
            var builder = makeBuilder(world: world, halfSpanMetres: 400)
            _ = builder.addBaseMap(Map3DBaseMap(areas: [lake]))
            builder.addWaterfowl(clearOf: [])
            return waterfowlInstances(in: builder).map(\.instance).sorted {
                ($0.model, $0.transform[12], $0.transform[14]) < ($1.model, $1.transform[12], $1.transform[14])
            }
        }

        let first = run()
        let second = run()
        XCTAssertFalse(first.isEmpty)
        XCTAssertEqual(first.count, second.count)
        for (a, b) in zip(first, second) {
            XCTAssertEqual(a.model, b.model)
            XCTAssertEqual(a.transform, b.transform)
        }
    }
}

import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1204 (NATURE-TREES-SHRUBS-GLB): verifies the 18 studio closed
/// low-poly tree and shrub models (6 tree species + 3 shrubs, near and `-far`),
/// their exact geometry, near/far height & envelope parity, palette purity,
/// LOD switching, regional/snow distribution, and sloped-terrain grounding.
/// Decision 1393 adds the banyan (near and `-far`), 20 models in all.
final class Map3DNatureTreesTests: XCTestCase {
    func testAllEighteenModelsDecodeAndMatchTriangleCountsAndFarRatio() throws {
        let expected: [(unit: Map3DNatureTrees.Unit, triangles: Int, widthX: Float, widthY: Float, height: Float)] = [
            (.sakura, 250, 6.39, 5.82, 7.00),
            (.sakuraFar, 106, 6.39, 5.82, 7.00),
            (.icho, 178, 4.72, 4.62, 8.00),
            (.ichoFar, 72, 4.72, 4.62, 8.00),
            (.broadleaf, 214, 5.42, 4.80, 7.60),
            (.broadleafFar, 90, 5.42, 4.80, 7.60),
            (.spruce, 228, 4.40, 4.40, 8.80),
            (.spruceFar, 100, 4.40, 4.40, 8.80),
            (.cypress, 192, 2.80, 2.80, 9.30),
            (.cypressFar, 88, 2.80, 2.80, 9.30),
            (.palm, 244, 4.97, 5.17, 8.32),
            (.palmFar, 106, 4.97, 5.17, 8.32),
            (.shrubRound, 96, 2.17, 2.04, 1.20),
            (.shrubRoundFar, 42, 2.17, 2.04, 1.20),
            (.shrubBank, 80, 2.50, 1.48, 1.12),
            (.shrubBankFar, 32, 2.50, 1.48, 1.12),
            (.shrubFlower, 98, 2.15, 2.10, 1.25),
            (.shrubFlowerFar, 44, 2.15, 2.10, 1.25),
            // Decision 1393: the banyan, measured from the decoded mesh.
            (.banyan, 614, 7.74, 7.38, 7.22),
            (.banyanFar, 260, 7.74, 7.38, 7.22),
        ]
        XCTAssertEqual(expected.count, Map3DNatureTrees.Unit.allCases.count)

        let pack = Map3DModelPack.standard
        let catalog = Map3DModelCatalog.standard
        let allowedColours = Set(Map3DNatureTrees.meshPalette)

        for spec in expected {
            let model = Map3DNatureTrees.model(spec.unit)
            XCTAssertEqual(model.name, spec.unit.modelName)
            XCTAssertEqual(model.triangleCount, spec.triangles, "\(spec.unit.modelName) triangle count")
            XCTAssertEqual(model.vertices.count, spec.triangles * 3)
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.005, "\(spec.unit.modelName) base must rest flat at z = 0")
            XCTAssertEqual(model.maximum.x - model.minimum.x, spec.widthX, accuracy: 0.05, "\(spec.unit.modelName) X span")
            XCTAssertEqual(model.maximum.y - model.minimum.y, spec.widthY, accuracy: 0.05, "\(spec.unit.modelName) Y span")
            XCTAssertEqual(model.maximum.z, spec.height, accuracy: 0.05, "\(spec.unit.modelName) height")

            // Registered in both pack and catalog with identical index.
            let packIndex = try XCTUnwrap(pack.index(of: spec.unit.modelName), spec.unit.modelName)
            XCTAssertEqual(catalog.index(of: spec.unit.modelName), packIndex, spec.unit.modelName)

            // Every vertex uses an opaque Map3DPalette colour, unit normal, and plain non-glowing layer.
            for v in model.vertices {
                XCTAssertTrue(allowedColours.contains(v.color), "\(spec.unit.modelName) colour not in meshPalette")
                XCTAssertEqual(v.color >> 24, 0xFF, "\(spec.unit.modelName) must be opaque palette colour")
                XCTAssertEqual(v.layer, Map3DVertex.plain, "\(spec.unit.modelName) must not glow")
                XCTAssertEqual(Map3DPoint(v.nx, v.ny, v.nz).length, 1, accuracy: 1e-3)
            }
        }

        // Near vs far LOD parity: strict < 50% triangles, <= 5% height and horizontal span delta.
        for near in Map3DNatureTrees.Unit.allCases where !near.isFar {
            let far = try XCTUnwrap(near.far, near.modelName)
            let nearModel = Map3DNatureTrees.model(near)
            let farModel = Map3DNatureTrees.model(far)
            XCTAssertLessThan(farModel.triangleCount * 2, nearModel.triangleCount,
                              "\(far.modelName) must stay strictly under 50% of \(near.modelName)")
            let dz = abs(farModel.maximum.z - nearModel.maximum.z) / max(nearModel.maximum.z, 0.01)
            let dx = abs((farModel.maximum.x - farModel.minimum.x) - (nearModel.maximum.x - nearModel.minimum.x))
                / max(nearModel.maximum.x - nearModel.minimum.x, 0.01)
            let dy = abs((farModel.maximum.y - farModel.minimum.y) - (nearModel.maximum.y - nearModel.minimum.y))
                / max(nearModel.maximum.y - nearModel.minimum.y, 0.01)
            XCTAssertLessThanOrEqual(dz, 0.05, "\(near.modelName) near/far height delta \(dz)")
            XCTAssertLessThanOrEqual(dx, 0.05, "\(near.modelName) near/far X span delta \(dx)")
            XCTAssertLessThanOrEqual(dy, 0.05, "\(near.modelName) near/far Y span delta \(dy)")
        }
    }

    /// Decision 1393: the banyan's palette slot appended after the 18 models'
    /// 15, none of which moved; its bark the 16th (`ballast`), its leaves the
    /// first four; the 18 never use the new slot. Both banyans are closed and
    /// come after the 18 in the pack.
    func testBanyanAppendsOnePaletteSlotAndKeepsTheEighteensSlots() throws {
        XCTAssertEqual(Map3DNatureTrees.meshPalette, [
            Map3DPalette.cityRoofs[3].color, Map3DPalette.containers[2], Map3DPalette.trackLawn, Map3DPalette.embankment,
            Map3DPalette.patinaGreen, Map3DPalette.trunk, Map3DPalette.timberSiding, Map3DPalette.houseWalls[1].color,
            Map3DPalette.houseWalls[2].color, Map3DPalette.taipeiTempleColumnRose, Map3DPalette.taipeiTempleSoffitWarm,
            Map3DPalette.hallWalls[4], Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.slatGold,
            Map3DPalette.taipeiTempleColumnDeep, Map3DPalette.ballast,
        ])
        XCTAssertEqual(Map3DPalette.ballast, Map3DColor.rgb(0x7E786D))
        let banyanColours = Set(Array(Map3DNatureTrees.meshPalette.prefix(4)) + [Map3DPalette.ballast])
        for unit in [Map3DNatureTrees.Unit.banyan, .banyanFar] {
            let model = Map3DNatureTrees.model(unit)
            XCTAssertEqual(Set(model.vertices.map(\.color)), banyanColours, unit.modelName)
            XCTAssertTrue(Map3DClosedMeshAudit.audit(model).isClosedOutwardCCW, unit.modelName)
            // The trunk at the origin: the box is centred on it.
            XCTAssertEqual(model.minimum.x + model.maximum.x, 0, accuracy: 0.01, unit.modelName)
            XCTAssertEqual(model.minimum.y + model.maximum.y, 0, accuracy: 0.01, unit.modelName)
        }
        for unit in Map3DNatureTrees.Unit.allCases where unit != .banyan && unit != .banyanFar {
            XCTAssertFalse(Map3DNatureTrees.model(unit).vertices.contains { $0.color == Map3DPalette.ballast }, unit.modelName)
        }
        XCTAssertEqual(Array(Map3DNatureTrees.Unit.allCases.suffix(2)), [.banyan, .banyanFar])
        XCTAssertEqual(Map3DNatureTrees.Unit.banyan.far, .banyanFar)
        XCTAssertTrue(Map3DNatureTrees.nearTreeUnits.contains(.banyan))
        XCTAssertFalse(Map3DNatureTrees.Unit.banyan.isShrub || Map3DNatureTrees.Unit.banyan.isConifer)
        let pack = Map3DModelPack.standard
        let lastOld = try XCTUnwrap(pack.index(of: Map3DNatureTrees.Unit.shrubFlowerFar.modelName))
        XCTAssertEqual(pack.index(of: Map3DNatureTrees.Unit.banyan.modelName), lastOld + 1)
        XCTAssertEqual(pack.index(of: Map3DNatureTrees.Unit.banyanFar.modelName), lastOld + 2)
    }

    func testLODSwapsAndSavingQualityClassification() throws {
        let pack = Map3DModelPack.standard
        let lod = Map3DPropLOD.Table(pack: pack)
        let leftOutSaving = Map3DProp.modelsLeftOut(.saving, in: pack)
        let leftOutAuto = Map3DProp.modelsLeftOut(.automatic, in: pack)
        XCTAssertTrue(leftOutAuto.isEmpty)

        for unit in Map3DNatureTrees.nearTreeUnits {
            let near = try XCTUnwrap(pack.index(of: unit.modelName))
            let far = try XCTUnwrap(pack.index(of: try XCTUnwrap(unit.far).modelName))
            XCTAssertEqual(lod.tier(of: near), .tall, unit.modelName)
            XCTAssertEqual(lod.tier(of: far), .tall, unit.modelName)
            XCTAssertFalse(leftOutSaving.contains(near), "\(unit.modelName) stays in saving mode")
            XCTAssertFalse(leftOutSaving.contains(far), "\(unit.modelName) far stays in saving mode")
            XCTAssertEqual(lod.drawn(model: near, chunkDistance: 100), near)
            XCTAssertEqual(lod.drawn(model: near, chunkDistance: Map3DNatureTrees.treeFarDistance), near)
            XCTAssertEqual(lod.drawn(model: near, chunkDistance: Map3DNatureTrees.treeFarDistance + 1), far)
            XCTAssertEqual(lod.drawn(model: near, chunkDistance: 2_500), far)
        }

        for unit in Map3DNatureTrees.nearShrubUnits {
            let near = try XCTUnwrap(pack.index(of: unit.modelName))
            let far = try XCTUnwrap(pack.index(of: try XCTUnwrap(unit.far).modelName))
            XCTAssertEqual(lod.tier(of: near), .small, unit.modelName)
            XCTAssertEqual(lod.tier(of: far), .small, unit.modelName)
            XCTAssertTrue(leftOutSaving.contains(near), "\(unit.modelName) left out in saving mode")
            XCTAssertTrue(leftOutSaving.contains(far), "\(unit.modelName) far left out in saving mode")
            XCTAssertEqual(lod.drawn(model: near, chunkDistance: 120), near)
            XCTAssertEqual(lod.drawn(model: near, chunkDistance: Map3DNatureTrees.shrubFarDistance), near)
            XCTAssertEqual(lod.drawn(model: near, chunkDistance: Map3DNatureTrees.shrubFarDistance + 1), far)
            XCTAssertEqual(lod.drawn(model: near, chunkDistance: Map3DPropLOD.smallDistance), far)
            XCTAssertNil(lod.drawn(model: near, chunkDistance: Map3DPropLOD.smallDistance + 1))
        }
    }

    func testRegionalDistributionCoversAllSpeciesAndSnowMapsKeepFrostedTrees() {
        let samples: [Float] = stride(from: Float(0.01), to: 1.0, by: 0.02).map { $0 }
        let regions: [Map3DStreetRegion] = [.taiwan, .japan, .hongKong, .finland]

        var seenTrees = Set<Map3DNatureTrees.Unit>()
        var seenShrubs = Set<Map3DNatureTrees.Unit>()
        for region in regions {
            for r in samples {
                if let u = Map3DNatureTrees.streetSpecies(region: region, snow: false, random: r) { seenTrees.insert(u) }
                if let u = Map3DNatureTrees.forestBroadleafSpecies(region: region, snow: false, random: r) { seenTrees.insert(u) }
                if let u = Map3DNatureTrees.yardSpecies(region: region, snow: false, random: r) { seenTrees.insert(u) }
                XCTAssertNil(Map3DNatureTrees.streetSpecies(region: region, snow: true, random: r))
                XCTAssertNil(Map3DNatureTrees.forestBroadleafSpecies(region: region, snow: true, random: r))
                XCTAssertNil(Map3DNatureTrees.yardSpecies(region: region, snow: true, random: r))
            }
        }
        for r in samples {
            if let u = Map3DNatureTrees.forestConiferSpecies(snow: false, random: r) { seenTrees.insert(u) }
            if let u = Map3DNatureTrees.shrubSpecies(bank: false, snow: false, random: r) { seenShrubs.insert(u) }
            if let u = Map3DNatureTrees.shrubSpecies(bank: true, snow: false, random: r) { seenShrubs.insert(u) }
            XCTAssertNil(Map3DNatureTrees.forestConiferSpecies(snow: true, random: r))
            XCTAssertNil(Map3DNatureTrees.shrubSpecies(bank: false, snow: true, random: r))
            XCTAssertNil(Map3DNatureTrees.shrubSpecies(bank: true, snow: true, random: r))
        }
        // Decision 1393: the banyan is drawn by the works kit's broadleaf
        // tree for now, not by the regional pickers.
        XCTAssertFalse(seenTrees.contains(.banyan))
        XCTAssertEqual(seenTrees, Set(Map3DNatureTrees.nearTreeUnits).subtracting([.banyan]), "all 6 picked tree species must be reachable")
        XCTAssertEqual(seenShrubs, Set(Map3DNatureTrees.nearShrubUnits), "all 3 shrub types must be reachable")
    }

    func testSlopeRootingSettlesDownhillEdgeWithoutOverSinking() throws {
        // Sloped terrain near Alishan, Taiwan (64 m elevation grid).
        var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: 23.5106, longitude: 120.8045, half: 200)
        var testedSloped = 0
        for x in stride(from: Float(-60), through: 60, by: 20) {
            for z in stride(from: Float(-60), through: 60, by: 20) {
                let centre = builder.drawnGround(x: x, z: z)
                let treeY = builder.naturePlantFootY(x: x, z: z, radius: 0.45, maxTuck: 0.25)
                let shrubY = builder.naturePlantFootY(x: x, z: z, radius: 1.0, maxTuck: 0.20)
                XCTAssertLessThanOrEqual(treeY, centre + 1e-5)
                XCTAssertGreaterThanOrEqual(treeY, centre - 0.25 - 1e-5)
                XCTAssertLessThanOrEqual(shrubY, centre + 1e-5)
                XCTAssertGreaterThanOrEqual(shrubY, centre - 0.20 - 1e-5)
                if centre - treeY > 0.02 { testedSloped += 1 }
            }
        }
        XCTAssertGreaterThan(testedSloped, 5, "Alishan terrain must exercise sloped rooting")
    }

    /// DISPATCH-CHECKLIST.md §5: writes binary meshes for `tools/layout-overview/render.py`
    /// showing all 6 tree species + 3 shrubs (near row and `-far` row) standing on
    /// real Taiwan sloped `drawnGround`, plus a flat urban plaza / street comparison.
    /// Skipped unless `NATURE_TREES_TERRAIN_DIR` is set.
    func testWriteNatureTreesOnRealTerrain() throws {
        guard let path = ProcessInfo.processInfo.environment["NATURE_TREES_TERRAIN_DIR"] else {
            throw XCTSkip("NATURE_TREES_TERRAIN_DIR not set")
        }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        func writeBin(_ mesh: Map3DMesh, to url: URL) throws {
            var data = Data()
            func put<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
            put(UInt32(mesh.vertices.count))
            put(UInt32(mesh.indices.count))
            for v in mesh.vertices {
                for value in [v.x, v.y, v.z, v.nx, v.ny, v.nz] { put(value) }
                put(v.color)
                put(v.layer)
            }
            for index in mesh.indices { put(index) }
            put(UInt32(0))
            put(Float(0))
            try data.write(to: url)
        }

        func appendModel(_ model: Map3DModelPack.Model, at foot: Map3DPoint, yaw: Float, scale: Float, to mesh: inout Map3DMesh) {
            let c = cosf(yaw), s = sinf(yaw)
            let along = Map3DPoint(c, 0, s)
            let left = Map3DPoint(along.z, 0, -along.x)
            let up = Map3DPoint(0, 1, 0)
            var verts: [Map3DVertex] = []
            verts.reserveCapacity(model.vertices.count)
            for v in model.vertices {
                let p = foot + along * (v.x * scale) + left * (v.y * scale) + up * (v.z * scale)
                let n = (along * v.nx + left * v.ny + up * v.nz).normalized ?? up
                verts.append(Map3DVertex(p, normal: n, color: v.color, u: v.u, v: v.v, layer: v.layer))
            }
            let idx = (0..<UInt32(verts.count)).map { $0 }
            mesh.append(Map3DMesh(vertices: verts, indices: idx))
        }

        func makeGroundMesh(builder: inout Map3DScene.Builder, x0: Float, x1: Float, z0: Float, z1: Float, step: Float, colour: UInt32) -> Map3DMesh {
            let columns = Int(((x1 - x0) / step).rounded(.up))
            let rows = Int(((z1 - z0) / step).rounded(.up))
            var points: [Map3DVertex] = [], corners: [UInt32] = []
            for row in 0...rows {
                for column in 0...columns {
                    let x = x0 + Float(column) * step, z = z0 + Float(row) * step
                    points.append(Map3DVertex(Map3DPoint(x, builder.drawnGround(x: x, z: z), z),
                                              normal: Map3DPoint(0, 1, 0), color: colour, u: 0, v: 0, layer: Map3DVertex.plain))
                }
            }
            for row in 0..<rows {
                for column in 0..<columns {
                    let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                    corners += [a, c, b, b, c, d]
                }
            }
            return Map3DMesh(vertices: points, indices: corners)
        }

        // 1. Sloped mountain hillside (Alishan, 23.5106, 120.8045): near row in front, far row behind.
        var (slopeBuilder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: 23.5106, longitude: 120.8045, half: 200)
        var slopeMesh = makeGroundMesh(builder: &slopeBuilder, x0: -26, x1: 26, z0: -18, z1: 18, step: 1, colour: Map3DPalette.cover(.grass))
        let trees: [Map3DNatureTrees.Unit] = [.sakura, .icho, .broadleaf, .spruce, .cypress, .palm]
        let shrubs: [Map3DNatureTrees.Unit] = [.shrubRound, .shrubBank, .shrubFlower]
        for (i, unit) in trees.enumerated() {
            let x = Float(-20 + i * 8)
            let zNear: Float = -3
            let zFar: Float = -12
            let yNear = slopeBuilder.naturePlantFootY(x: x, z: zNear, radius: 0.45, maxTuck: 0.25)
            let yFar = slopeBuilder.naturePlantFootY(x: x, z: zFar, radius: 0.45, maxTuck: 0.25)
            appendModel(Map3DNatureTrees.model(unit), at: Map3DPoint(x, yNear, zNear), yaw: 0, scale: 1, to: &slopeMesh)
            appendModel(Map3DNatureTrees.model(unit.far!), at: Map3DPoint(x, yFar, zFar), yaw: 0, scale: 1, to: &slopeMesh)
        }
        for (i, unit) in shrubs.enumerated() {
            let x = Float(-12 + i * 12)
            let zNear: Float = 8
            let zFar: Float = 13
            let yNear = slopeBuilder.naturePlantFootY(x: x, z: zNear, radius: 1.0, maxTuck: 0.20)
            let yFar = slopeBuilder.naturePlantFootY(x: x, z: zFar, radius: 1.0, maxTuck: 0.20)
            appendModel(Map3DNatureTrees.model(unit), at: Map3DPoint(x, yNear, zNear), yaw: 0, scale: 1, to: &slopeMesh)
            appendModel(Map3DNatureTrees.model(unit.far!), at: Map3DPoint(x, yFar, zFar), yaw: 0, scale: 1, to: &slopeMesh)
        }
        let gMin = slopeMesh.vertices.map(\.y).min() ?? 0
        let gMax = slopeMesh.vertices.map(\.y).max() ?? 0
        print(String(format: "NATURE-TREES slope dump: y range %.2f...%.2f m, %d triangles", gMin, gMax, slopeMesh.triangleCount))
        try writeBin(slopeMesh, to: directory.appendingPathComponent("slope-near-far.bin"))

        // 2. Flat urban park/boulevard (Taipei, 25.0478, 121.5170): close-up lineup of all 9 near models.
        var (flatBuilder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: 25.0478, longitude: 121.5170, half: 200)
        var flatMesh = makeGroundMesh(builder: &flatBuilder, x0: -26, x1: 26, z0: -12, z1: 12, step: 1, colour: Map3DPalette.cover(.park))
        for (i, unit) in trees.enumerated() {
            let x = Float(-20 + i * 8), z: Float = -2
            let y = flatBuilder.drawnGround(x: x, z: z)
            appendModel(Map3DNatureTrees.model(unit), at: Map3DPoint(x, y, z), yaw: 0.4, scale: 1, to: &flatMesh)
        }
        for (i, unit) in shrubs.enumerated() {
            let x = Float(-10 + i * 10), z: Float = 6
            let y = flatBuilder.drawnGround(x: x, z: z)
            appendModel(Map3DNatureTrees.model(unit), at: Map3DPoint(x, y, z), yaw: 0.2, scale: 1, to: &flatMesh)
        }
        try writeBin(flatMesh, to: directory.appendingPathComponent("park-lineup.bin"))

        // 3. Dedicated close-up of the 3 shrubs (near vs far) on real sloped terrain.
        var shrubMesh = makeGroundMesh(builder: &slopeBuilder, x0: -10, x1: 10, z0: -6, z1: 6, step: 0.5, colour: Map3DPalette.cover(.grass))
        for (i, unit) in shrubs.enumerated() {
            let x = Float(-6 + i * 6)
            let yNear = slopeBuilder.naturePlantFootY(x: x, z: 2.0, radius: 1.0, maxTuck: 0.20)
            let yFar = slopeBuilder.naturePlantFootY(x: x, z: -2.5, radius: 1.0, maxTuck: 0.20)
            appendModel(Map3DNatureTrees.model(unit), at: Map3DPoint(x, yNear, 2.0), yaw: 0, scale: 1, to: &shrubMesh)
            appendModel(Map3DNatureTrees.model(unit.far!), at: Map3DPoint(x, yFar, -2.5), yaw: 0, scale: 1, to: &shrubMesh)
        }
        try writeBin(shrubMesh, to: directory.appendingPathComponent("shrubs-slope.bin"))
    }
}

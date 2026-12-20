import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1668: Wave B3-C suburban courtyard detached houses (Group A, static
/// 11-slot ``Map3DPalette``, `+X` front) and Nordic steep-pitched townhouse /
/// corner mansard apartment (Group B, dynamic 9-slot ``Map3DNordicHouses``,
/// `-Y` front) — all 8 GLB meshes (4 near + 4 `-far`), palette invariants,
/// orientation, `roofTop` far height consistency, and non-overwrite guards.
final class Map3DWaveB3ResidentialTests: XCTestCase {
    private struct MeshSpec {
        let name: String
        let triangles: Int
        let x: Float
        let y: Float
        let z: Float
    }

    // MARK: - Group A: Suburban Courtyard Houses (Static 11-Slot, +X Front)

    func testGroupASuburbanModelsDecodeClosedCenteredAndWithinBudget() throws {
        let specs: [(house: Map3DResidentialKit.SuburbanHouse, far: Bool, spec: MeshSpec)] = [
            (.courtyardA, false, MeshSpec(name: "suburban-house-courtyard-a", triangles: 672, x: 10.50, y: 9.00, z: 6.80)),
            (.courtyardA, true, MeshSpec(name: "suburban-house-courtyard-a-far", triangles: 310, x: 10.50, y: 9.00, z: 6.80)),
            (.courtyardB, false, MeshSpec(name: "suburban-house-courtyard-b", triangles: 744, x: 11.50, y: 8.50, z: 7.60)),
            (.courtyardB, true, MeshSpec(name: "suburban-house-courtyard-b-far", triangles: 316, x: 11.50, y: 8.50, z: 7.60)),
        ]
        let allowed = Set(Map3DWaveB3Residential.suburbanPalette)
        for entry in specs {
            let model = Map3DResidentialKit.model(for: entry.house, far: entry.far)
            let direct = try XCTUnwrap(Map3DWaveB3Residential.suburbanModel(entry.house.studioUnit, far: entry.far), entry.spec.name)
            XCTAssertEqual(model.name, entry.spec.name)
            XCTAssertEqual(model.vertices, direct.vertices, entry.spec.name)
            XCTAssertEqual(model.triangleCount, entry.spec.triangles, entry.spec.name)
            XCTAssertEqual(model.maximum.x - model.minimum.x, entry.spec.x, accuracy: 0.002, entry.spec.name)
            XCTAssertEqual(model.maximum.y - model.minimum.y, entry.spec.y, accuracy: 0.002, entry.spec.name)
            XCTAssertEqual(model.maximum.z, entry.spec.z, accuracy: 0.002, entry.spec.name)
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.001, entry.spec.name + " grounded")
            XCTAssertEqual(model.minimum.x + model.maximum.x, 0, accuracy: 0.002, entry.spec.name + " x-centred")
            XCTAssertEqual(model.minimum.y + model.maximum.y, 0, accuracy: 0.002, entry.spec.name + " y-centred")
            XCTAssertTrue(model.vertices.contains { $0.nz < -0.5 }, entry.spec.name + " closed underside")
            for v in model.vertices {
                XCTAssertTrue([v.x, v.y, v.z, v.nx, v.ny, v.nz].allSatisfy(\.isFinite), entry.spec.name)
                XCTAssertEqual(v.color >> 24, 255, entry.spec.name + " opaque")
                XCTAssertTrue(allowed.contains(v.color), entry.spec.name + " outside static 11-slot palette")
                XCTAssertEqual(v.layer, Map3DVertex.plain, entry.spec.name)
                XCTAssertEqual(v.nx * v.nx + v.ny * v.ny + v.nz * v.nz, 1, accuracy: 0.0001, entry.spec.name)
            }
            let audit = Map3DClosedMeshAudit.audit(model)
            XCTAssertTrue(audit.isClosedOutwardCCW, entry.spec.name + " closed outward CCW")
            XCTAssertEqual(audit.degenerateTriangleCount, 0, entry.spec.name)
        }
        // Far meshes stay strictly under 50% of near triangles and keep identical envelopes.
        for house in Map3DResidentialKit.SuburbanHouse.allCases {
            let near = Map3DResidentialKit.model(for: house, far: false)
            let far = Map3DResidentialKit.model(for: house, far: true)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, house.id)
            XCTAssertEqual(far.minimum.x, near.minimum.x, accuracy: 0.002, house.id)
            XCTAssertEqual(far.maximum.x, near.maximum.x, accuracy: 0.002, house.id)
            XCTAssertEqual(far.minimum.y, near.minimum.y, accuracy: 0.002, house.id)
            XCTAssertEqual(far.maximum.y, near.maximum.y, accuracy: 0.002, house.id)
            XCTAssertEqual(far.maximum.z, near.maximum.z, accuracy: 0.002, house.id)
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), house.id)
        }
    }

    /// Group A uses 11 static slots mapped 1-to-1 to existing ``Map3DPalette``
    /// constants with zero custom colours (checked locally to avoid touching
    /// `Map3DPaletteGuardTests.swift`).
    func testGroupAPaletteHasZeroCustomColoursAndMatchesMap3DPalette() throws {
        XCTAssertEqual(Map3DWaveB3Residential.suburbanPalette, [
            Map3DPalette.schoolWalls,
            Map3DPalette.tileWhite,
            Map3DPalette.terrazzo,
            Map3DPalette.concrete,
            Map3DPalette.steel,
            Map3DPalette.mtrCharcoal,
            Map3DPalette.slateRoofTile,
            Map3DPalette.terracottaTile,
            Map3DPalette.heritageBrick,
            Map3DPalette.timber,
            Map3DPalette.paneSky,
        ])
        let expectedHex: [UInt32] = [
            0xEFE5CF, 0xEDEFF0, 0xE3DCCB, 0xCFCBC2, 0x8A9099, 0x464B51,
            0x4F5660, 0xB56A4C, 0x9E5846, 0x9A7657, 0x7A93A6,
        ]
        XCTAssertEqual(Map3DWaveB3Residential.suburbanPalette, expectedHex.map(Map3DColor.rgb))
        let paletteColours = Set(
            Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles())
                .compactMap { UInt32($0, radix: 16).map(Map3DColor.rgb) }
        )
        for colour in Map3DWaveB3Residential.suburbanPalette {
            XCTAssertTrue(paletteColours.contains(colour), "colour \(String(colour, radix: 16)) must exist in Map3DPalette")
        }
        // Roof lightness contrast passes the map's ΔL* >= 12 threshold.
        for house in Map3DResidentialKit.SuburbanHouse.allCases {
            var builder = StationKitBuilder()
            builder.add(Map3DResidentialKit.model(for: house), at: .zero)
            let subject = RoofContrast.Subject(
                family: "wave-b3-suburban",
                name: house.id,
                mesh: builder.mesh,
                look: { Map3DLook.colour($0, strength: Map3DLook.close) }
            )
            let contrast = try XCTUnwrap(RoofContrast(subject).now, house.id)
            XCTAssertTrue(contrast.passes(Map3DRoofContrastTests.least), "\(house.id) roof ΔL*=\(contrast.roof) edge=\(contrast.edge)")
        }
    }

    /// Group A faces `+X` (street front): R1's timber porch stands at `+X` and
    /// its steel carport on `-Y`; R2's wooden entrance door faces `+X` beneath
    /// its `+X` upper balcony.
    func testGroupAFacesPlusX() {
        for far in [false, true] {
            let houseA = Map3DResidentialKit.model(for: .courtyardA, far: far)
            // Concrete porch/steps reach the +X front edge; steel carport posts sit on -Y.
            let frontConcrete = houseA.vertices.filter { $0.color == Map3DPalette.concrete && $0.x > 4.5 }
            XCTAssertFalse(frontConcrete.isEmpty, "R1 +X front porch steps (far=\(far))")
            let carportSteel = houseA.vertices.filter { $0.color == Map3DPalette.steel }
            XCTAssertFalse(carportSteel.isEmpty, "R1 -Y carport posts (far=\(far))")
            XCTAssertTrue(carportSteel.allSatisfy { $0.y < -4.0 }, "R1 carport sits on -Y side (far=\(far))")

            let houseB = Map3DResidentialKit.model(for: .courtyardB, far: far)
            let doorTimber = houseB.vertices.filter { $0.color == Map3DPalette.timber }
            XCTAssertFalse(doorTimber.isEmpty, "R2 +X entrance door (far=\(far))")
            XCTAssertTrue(doorTimber.allSatisfy { $0.x > 2.0 }, "R2 entrance door sits on +X side (far=\(far))")
            XCTAssertTrue(doorTimber.contains { $0.nx > 0.99 }, "R2 entrance door faces +X (far=\(far))")
            let balconySteel = houseB.vertices.filter { $0.color == Map3DPalette.steel }
            XCTAssertFalse(balconySteel.isEmpty, "R2 +X upper balcony rail (far=\(far))")
            XCTAssertTrue(balconySteel.allSatisfy { $0.x > 2.0 }, "R2 balcony sits above +X entrance (far=\(far))")
        }
    }

    /// Group A wires cleanly into ``Map3DResidentialKit`` via ``SuburbanHouse``,
    /// ``Map3DModelPack/init(suburbanHouses:far:includeStandard:)``, and the
    /// ``Map3DResidentialKit/Example/suburbanCourtyard`` near & far scenes.
    func testGroupAResidentialKitExampleAndPack() throws {
        let pack = Map3DModelPack(suburbanHouses: Map3DResidentialKit.SuburbanHouse.allCases)
        XCTAssertEqual(pack.models.count, 2)
        XCTAssertEqual(pack.index(of: "suburban-house-courtyard-a"), 0)
        XCTAssertEqual(pack.index(of: "suburban-house-courtyard-b"), 1)
        for house in Map3DResidentialKit.SuburbanHouse.allCases {
            XCTAssertEqual(house.mount, .ground)
            XCTAssertEqual(house.connectors.count, 1)
            XCTAssertEqual(house.connectors[0].normal, Map3DPoint(0, 0, -1))
        }

        let scene = Map3DResidentialKit.model(for: .suburbanCourtyard)
        XCTAssertEqual(scene.name, "residential-example-suburbanCourtyard")
        XCTAssertGreaterThan(scene.triangleCount, 672 + 744)
        XCTAssertLessThanOrEqual(scene.triangleCount, Map3DModelPack.Model.maximumTriangles)
        XCTAssertEqual(scene.minimum.z, 0, accuracy: 0.001)
        XCTAssertLessThanOrEqual(scene.maximum.x - scene.minimum.x, 34.01)
        XCTAssertLessThanOrEqual(scene.maximum.y - scene.minimum.y, 34.01)

        // Two houses placed at z = -8 and z = +8 in builder coords (native y = +8 and y = -8)
        // stay cleanly separated (> 7 m gap).
        let houseA = Map3DResidentialKit.model(for: .courtyardA)
        let houseB = Map3DResidentialKit.model(for: .courtyardB)
        let houseALeft = 8 + houseA.minimum.y // 8 - 4.5 = 3.5
        let houseBRight = -8 + houseB.maximum.y // -8 + 4.25 = -3.75
        XCTAssertGreaterThan(houseALeft - houseBRight, 7.0)

        let farScene = try XCTUnwrap(Map3DResidentialKit.farModel(for: .suburbanCourtyard))
        XCTAssertEqual(farScene.name, "residential-example-suburbanCourtyard-far")
        XCTAssertEqual(farScene.triangleCount, 310 + 316)
        XCTAssertEqual(farScene.minimum.z, 0, accuracy: 0.001)
        XCTAssertTrue(Set(farScene.vertices.map(\.color)).isSubset(of: Set(Map3DWaveB3Residential.suburbanPalette)))
        for example in Map3DResidentialKit.Example.allCases where example != .suburbanCourtyard {
            XCTAssertNil(Map3DResidentialKit.farModel(for: example), example.id)
        }
    }

    // MARK: - Group B: Nordic Townhouse & Corner Mansard (Dynamic 9-Slot, -Y Front)

    func testGroupBNordicModelsDecodeClosedCenteredAndAlignedTo9DynamicSlots() throws {
        let specs: [(unit: Map3DNordicHouses.Unit, far: Bool, spec: MeshSpec, roofTop: Float)] = [
            (.townhousePitched, false, MeshSpec(name: "nordic-townhouse-pitched", triangles: 1092, x: 14.00, y: 9.50, z: 12.20), 11.55),
            (.townhousePitched, true, MeshSpec(name: "nordic-townhouse-pitched-far", triangles: 476, x: 14.00, y: 9.50, z: 12.20), 11.55),
            (.cornerMansard, false, MeshSpec(name: "nordic-corner-mansard", triangles: 1074, x: 18.00, y: 14.00, z: 17.50), 16.80),
            (.cornerMansard, true, MeshSpec(name: "nordic-corner-mansard-far", triangles: 522, x: 18.00, y: 14.00, z: 17.50), 16.80),
        ]
        for entry in specs {
            let model = try XCTUnwrap(Map3DWaveB3Residential.nordicModel(entry.unit, far: entry.far), entry.spec.name)
            XCTAssertEqual(model.name, entry.spec.name)
            XCTAssertEqual(model.triangleCount, entry.spec.triangles, entry.spec.name)
            XCTAssertEqual(model.maximum.x - model.minimum.x, entry.spec.x, accuracy: 0.002, entry.spec.name)
            XCTAssertEqual(model.maximum.y - model.minimum.y, entry.spec.y, accuracy: 0.002, entry.spec.name)
            XCTAssertEqual(model.maximum.z, entry.spec.z, accuracy: 0.002, entry.spec.name)
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.001, entry.spec.name + " grounded")
            XCTAssertEqual(model.minimum.x + model.maximum.x, 0, accuracy: 0.002, entry.spec.name + " x-centred")
            XCTAssertEqual(model.minimum.y + model.maximum.y, 0, accuracy: 0.002, entry.spec.name + " y-centred")
            XCTAssertTrue(model.vertices.contains { $0.nz < -0.5 }, entry.spec.name + " closed underside")
            // Every triangle carries a valid 0..8 dynamic slot index matching Map3DNordicHouses.Material.
            let slotIndices = Set(model.vertices.map { Int($0.color) })
            XCTAssertTrue(slotIndices.allSatisfy { (0..<Map3DNordicHouses.Material.allCases.count).contains($0) }, entry.spec.name)
            XCTAssertTrue(slotIndices.contains(Map3DNordicHouses.Material.wall.rawValue), entry.spec.name)
            XCTAssertTrue(slotIndices.contains(Map3DNordicHouses.Material.roof.rawValue), entry.spec.name)
            XCTAssertTrue(slotIndices.contains(Map3DNordicHouses.Material.trim.rawValue), entry.spec.name)
            XCTAssertTrue(slotIndices.contains(Map3DNordicHouses.Material.glass.rawValue), entry.spec.name + " pane maps to slot 3")
            // Roof top matches expected ridge/mansard platform (strictly below chimney).
            let roofMaxZ = try XCTUnwrap(
                model.vertices.lazy.filter { Int($0.color) == Map3DNordicHouses.Material.roof.rawValue }.map(\.z).max(),
                entry.spec.name
            )
            XCTAssertEqual(roofMaxZ, entry.roofTop, accuracy: 0.002, entry.spec.name + " roofTop")
            XCTAssertLessThan(roofMaxZ, model.maximum.z - 0.5, entry.spec.name + " chimney stands above roofTop")
            // Closed outward CCW manifold check.
            let audit = Map3DClosedMeshAudit.audit(model)
            XCTAssertTrue(audit.isClosedOutwardCCW, entry.spec.name + " closed outward CCW")
            XCTAssertEqual(audit.degenerateTriangleCount, 0, entry.spec.name)
        }
        // Far models stay strictly under 50% of near triangles and use a subset of near slots.
        for unit in Map3DWaveB3Residential.nordicUnits {
            let near = try XCTUnwrap(Map3DNordicHouses.models[unit], unit.rawValue)
            let far = try XCTUnwrap(Map3DNordicHouses.farModels[unit], unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue)
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), unit.rawValue)
        }
    }

    /// Group B faces `-Y`: R3's twin-leaf entrance sits centred at `-Y` and the
    /// entire mesh is X-mirror symmetric; R4's stacked balconies sit in the
    /// `+X/-Y` 45° chamfer corner. Dynamic 9-slot recolouring tracks wall, roof
    /// and pale-wall trim darkening.
    func testGroupBMinusYOrientationChamferAndDynamicRecolouring() throws {
        // R3: -Y entrance door & strict X = 0 mirror symmetry (near & far).
        for far in [false, true] {
            let r3 = try XCTUnwrap(Map3DWaveB3Residential.nordicModel(.townhousePitched, far: far))
            let doorVerts = r3.vertices.filter { Int($0.color) == Map3DNordicHouses.Material.door.rawValue }
            XCTAssertFalse(doorVerts.isEmpty)
            XCTAssertTrue(doorVerts.allSatisfy { $0.y < -3.5 }, "R3 door sits on -Y street front (far=\(far))")
            XCTAssertTrue(doorVerts.contains { $0.ny < -0.99 }, "R3 door faces -Y (far=\(far))")
            let minDoorX = try XCTUnwrap(doorVerts.map(\.x).min())
            let maxDoorX = try XCTUnwrap(doorVerts.map(\.x).max())
            XCTAssertEqual(minDoorX + maxDoorX, 0, accuracy: 0.002, "R3 door centred on X=0 (far=\(far))")

            let mirrored = Set(r3.vertices.map {
                "\(Int((-$0.x * 1000).rounded())),\(Int(($0.y * 1000).rounded())),\(Int(($0.z * 1000).rounded())),\($0.color)"
            })
            for v in r3.vertices {
                let key = "\(Int((v.x * 1000).rounded())),\(Int((v.y * 1000).rounded())),\(Int((v.z * 1000).rounded())),\(v.color)"
                XCTAssertTrue(mirrored.contains(key), "R3 vertex \(key) lacks X-mirror partner (far=\(far))")
            }

            // R4: balconies strictly in the +X/-Y chamfer corner.
            let r4 = try XCTUnwrap(Map3DWaveB3Residential.nordicModel(.cornerMansard, far: far))
            let balconyVerts = r4.vertices.filter { Int($0.color) == Map3DNordicHouses.Material.balcony.rawValue }
            XCTAssertFalse(balconyVerts.isEmpty)
            XCTAssertTrue(balconyVerts.allSatisfy { $0.x > 6.0 && $0.y < -4.0 }, "R4 chamfer balconies sit at +X/-Y (far=\(far))")
        }

        // Dynamic 9-slot recolouring across three Nordic wall colours (red ochre, yellow ochre, pale white).
        let ochreWall = Map3DNordic.houseWalls[0]
        let redOchreWall = Map3DNordic.houseWalls[5]
        let paleWhiteWall = Map3DNordic.houseWalls[3]
        let roofA = Map3DNordic.pitchedRoofs[0]
        let roofB = Map3DNordic.pitchedRoofs[7]

        for unit in Map3DWaveB3Residential.nordicUnits {
            let red = try XCTUnwrap(Map3DWaveB3Residential.recolouredNordicModel(unit, wall: redOchreWall, roof: roofA))
            let yellow = try XCTUnwrap(Map3DWaveB3Residential.recolouredNordicModel(unit, wall: ochreWall, roof: roofB))
            let white = try XCTUnwrap(Map3DWaveB3Residential.recolouredNordicModel(unit, wall: paleWhiteWall, roof: roofA))

            XCTAssertTrue(red.vertices.contains { $0.color == redOchreWall })
            XCTAssertTrue(red.vertices.contains { $0.color == roofA })
            XCTAssertTrue(red.vertices.contains { $0.color == paleWhiteWall }, "dark wall keeps crisp white trim")
            XCTAssertTrue(yellow.vertices.contains { $0.color == ochreWall })
            XCTAssertTrue(yellow.vertices.contains { $0.color == roofB })
            XCTAssertTrue(white.vertices.contains { $0.color == paleWhiteWall })
            XCTAssertTrue(white.vertices.contains { $0.color == Map3DNordic.trim }, "pale wall deepens trim")
            XCTAssertNotEqual(red.vertices.map(\.color), yellow.vertices.map(\.color))
        }
    }

    /// Group B integrates into ``Map3DNordicHouses/unit`` and
    /// ``Map3DScene/Builder/addRealBuilding`` with consistent `roofTop` far
    /// heights on rectangular and non-rectangular footprints, plus street- and
    /// corner-facing orientation via ``Map3DNordicHouses/prefersBackLeft``.
    func testGroupBSceneFittingRoofTopAndStreetOrientation() throws {
        typealias U = Map3DNordicHouses
        XCTAssertEqual(U.unit(kind: .flats, storeys: 3, pitched: false, length: 14, width: 9.5), .townhousePitched)
        XCTAssertEqual(U.unit(kind: .shophouse, storeys: 3, pitched: false, length: 14, width: 9.5), .townhousePitched)
        XCTAssertEqual(U.unit(kind: .flats, storeys: 4, pitched: false, length: 14, width: 9.5), .townhousePitched)
        XCTAssertEqual(U.unit(kind: .flats, storeys: 4, pitched: false, length: 18, width: 14), .cornerMansard)
        XCTAssertEqual(U.unit(kind: .shophouse, storeys: 4, pitched: false, length: 18, width: 14), .cornerMansard)
        XCTAssertEqual(U.unit(kind: .flats, storeys: 5, pitched: false, length: 18, width: 14), .cornerMansard)
        XCTAssertEqual(U.unit(kind: .shophouse, storeys: 5, pitched: false, length: 18, width: 14), .cornerMansard)
        XCTAssertNil(U.unit(kind: .office, storeys: 4, pitched: false, length: 18, width: 14))

        // Near vs far roofTop height consistency in Rovaniemi world (rectangular and 5-corner outlines).
        let world = GameWorld.newOverseasGame(try RovaniemiRailwaysTests.ground())
        let cases: [(unit: U.Unit, kind: Map3DScene.Builder.RealKind, storeys: Int, height: Float, roofTop: Float)] = [
            (.townhousePitched, .flats, 3, 9.6, 11.55),
            (.townhousePitched, .shophouse, 3, 10.5, 11.55),
            (.cornerMansard, .flats, 4, 12.8, 16.80),
            (.cornerMansard, .shophouse, 5, 16.0, 16.80),
        ]
        for entry in cases {
            let roof = try XCTUnwrap(U.roofTop[entry.unit], entry.unit.rawValue)
            XCTAssertEqual(roof, entry.roofTop, accuracy: 0.002, entry.unit.rawValue)
            let (length, width) = entry.unit.body
            let rect = [Map3DPoint(0, 0, 0), Map3DPoint(length, 0, 0), Map3DPoint(length, 0, width), Map3DPoint(0, 0, width)]
            let ragged = rect + [Map3DPoint(0, 0, width / 2)]
            for (ring, label) in [(rect, "rect"), (ragged, "ragged")] {
                func build(_ target: Map3DScene.Builder.Target, tall: Float) -> Map3DMesh {
                    var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
                    builder.target = target
                    builder.addRealBuilding([[ring]], ground: 3, height: tall, storeys: entry.storeys, kind: entry.kind)
                    let meshes = target == .far ? builder.farMeshes : builder.nearMeshes
                    return meshes.values.reduce(into: Map3DMesh()) { $0.append($1) }
                }
                let nearMesh = build(.near, tall: entry.height)
                let farMesh = build(.far, tall: entry.height)
                let nearTop = try XCTUnwrap(nearMesh.vertices.map(\.y).max())
                let farTop = try XCTUnwrap(farMesh.vertices.map(\.y).max())
                let expectedTriangles = try XCTUnwrap(U.models[entry.unit]).triangleCount
                // Exact studio model triangles, plus optional 8-triangle uncapped foot skirt on slope.
                XCTAssertTrue(nearMesh.triangleCount == expectedTriangles || nearMesh.triangleCount == expectedTriangles + 8,
                              "\(entry.unit.rawValue) \(label): got \(nearMesh.triangleCount), expected \(expectedTriangles) (+0 or +8 skirt)")
                XCTAssertGreaterThanOrEqual(nearTop, 3 + roof - 0.001, "\(entry.unit.rawValue) \(label)")
                XCTAssertLessThanOrEqual(nearTop, 3 + roof + 1.0, "\(entry.unit.rawValue) \(label)")
                XCTAssertEqual(farTop, 3 + roof, accuracy: 0.002, "\(entry.unit.rawValue) \(label)")
                XCTAssertEqual(build(.far, tall: entry.height + 6).vertices.map(\.y).max() ?? .nan, farTop, accuracy: 0.001)
            }
        }

        // Street-facing orientation: along = +X -> front = -(up × +X) = +Z (south).
        func streetCell(at p: Map3DPoint) -> Map3DScene.ChunkKey {
            let cell = Map3DScene.Builder.streetCell
            return Map3DScene.ChunkKey(column: Int((p.x / cell).rounded(.down)), row: Int((p.z / cell).rounded(.down)))
        }
        let base = Map3DPoint(100, 0, 100)
        let along = Map3DPoint(1, 0, 0)
        // Street on south (+Z) & east (+X): prefers backLeft == true so +X/-Y chamfer faces (+X, +Z).
        let southEastStreets: Set<Map3DScene.ChunkKey> = [
            streetCell(at: base + Map3DPoint(0, 0, 11)), // 4 m south of 14 m wide building
            streetCell(at: base + Map3DPoint(13, 0, 0)), // 4 m east of 18 m long building
        ]
        XCTAssertTrue(U.prefersBackLeft(for: .townhousePitched, base: base, along: along, length: 14, width: 9.5, streets: southEastStreets, fallback: false))
        XCTAssertTrue(U.prefersBackLeft(for: .cornerMansard, base: base, along: along, length: 18, width: 14, streets: southEastStreets, fallback: false))

        // Street on north (-Z) & west (-X): prefers backLeft == false so +X/-Y chamfer flips to (-X, -Z).
        let northWestStreets: Set<Map3DScene.ChunkKey> = [
            streetCell(at: base + Map3DPoint(0, 0, -11)),
            streetCell(at: base + Map3DPoint(-13, 0, 0)),
        ]
        XCTAssertFalse(U.prefersBackLeft(for: .townhousePitched, base: base, along: along, length: 14, width: 9.5, streets: northWestStreets, fallback: true))
        XCTAssertFalse(U.prefersBackLeft(for: .cornerMansard, base: base, along: along, length: 18, width: 14, streets: northWestStreets, fallback: true))

        // Verify appended cornerMansard balconies actually land in the chosen corner quadrant.
        let cornerModel = try XCTUnwrap(U.models[.cornerMansard])
        let sentinel: UInt32 = 0xFF12_3456
        var colours = U.colours(wall: Map3DNordic.blockWalls[0], roof: Map3DNordic.pitchedRoofs[0])
        colours[U.Material.balcony.rawValue] = sentinel

        var seMesh = Map3DMesh()
        seMesh.appendNordic(cornerModel, at: base, forward: along, scale: (1, 1), colours: colours, backLeft: true)
        let seBalcony = seMesh.vertices.filter { $0.color == sentinel }
        XCTAssertFalse(seBalcony.isEmpty)
        XCTAssertTrue(seBalcony.allSatisfy { $0.x > base.x + 6 && $0.z > base.z + 4 }, "SE corner places balconies in +X/+Z")

        var nwMesh = Map3DMesh()
        nwMesh.appendNordic(cornerModel, at: base, forward: along, scale: (1, 1), colours: colours, backLeft: false)
        let nwBalcony = nwMesh.vertices.filter { $0.color == sentinel }
        XCTAssertFalse(nwBalcony.isEmpty)
        XCTAssertTrue(nwBalcony.allSatisfy { $0.x < base.x - 6 && $0.z < base.z - 4 }, "NW corner places balconies in -X/-Z")
    }

    // MARK: - Non-Overwrite Guards

    /// Existing 5 Nordic houses and existing `player-house-kit` / 26 residential
    /// parts remain completely intact and are never overwritten by Wave B3-C.
    func testExistingFiveNordicModelsAndPlayerHouseKitArePreserved() throws {
        let originalNordic: [(unit: Map3DNordicHouses.Unit, triangles: Int, roofTop: Float)] = [
            (.houseA, 352, 6.8),
            (.houseB, 392, 5.2),
            (.houseC, 436, 8.0),
            (.block3, 540, 10.0),
            (.block5, 800, 16.0),
        ]
        for entry in originalNordic {
            let model = try XCTUnwrap(Map3DNordicHouses.models[entry.unit], entry.unit.rawValue)
            XCTAssertEqual(model.triangleCount, entry.triangles, entry.unit.rawValue)
            XCTAssertEqual(try XCTUnwrap(Map3DNordicHouses.roofTop[entry.unit]), entry.roofTop, accuracy: 0.01, entry.unit.rawValue)
            XCTAssertNil(Map3DNordicHouses.farModels[entry.unit], "original unit has no Wave B3-C far override")
            // Original five units ignore street-facing override and keep fallback verbatim.
            XCTAssertTrue(Map3DNordicHouses.prefersBackLeft(for: entry.unit, base: .zero, along: Map3DPoint(1, 0, 0),
                                                            length: entry.unit.body.length, width: entry.unit.body.width,
                                                            streets: [], fallback: true))
            XCTAssertFalse(Map3DNordicHouses.prefersBackLeft(for: entry.unit, base: .zero, along: Map3DPoint(1, 0, 0),
                                                             length: entry.unit.body.length, width: entry.unit.body.width,
                                                             streets: [], fallback: false))
        }
        XCTAssertEqual(Map3DNordicHouses.Unit.allCases.count, 7)

        // Player house kit (5 placed house layouts) & 26 residential kit parts stay untouched.
        XCTAssertEqual(Map3DPlacedHouses.count, 5)
        XCTAssertEqual(Map3DScene.Builder.placedHouseLayouts.count, 5)
        XCTAssertEqual(Map3DResidentialKit.Part.allCases.count, 26)
        XCTAssertEqual(Map3DResidentialKit.Part.allCases.filter { $0.category == .home }.count, 10)
        // Confirm placed houses do not accidentally swap to suburban-house-courtyard-a/b triangle counts.
        let suburbanTriCounts: Set<Int> = [672, 744]
        for i in 0..<Map3DPlacedHouses.count {
            XCTAssertFalse(suburbanTriCounts.contains(Map3DPlacedHouses.model(i).triangleCount), "placed-house-\(i)")
        }
    }
}

import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1667: verifies Wave B2-A (harbor working fleet: 3 models, 6 GLBs)
/// and Wave B2-B (harbor gantry crane, modular pier, and 4 coastal camp pieces:
/// 6 models, 8 GLBs) — 14 GLBs total at `perMetre = 1000` sharing a single
/// 14-slot zero-custom-colour ``Map3DPalette`` table.
final class Map3DWaveB2HarborCoastalTests: XCTestCase {
    private typealias Wave = Map3DHarborWaveB2

    /// All 14 GLB entries exist in `Map3DHarborWaveB2Mesh.encoded`, decode cleanly
    /// at `perMetre = 1000` with zero dropped faces, finite unit normals, opaque
    /// alpha, downward undersides, and exact triangle counts / envelopes / LOD ratios.
    func testAll14EncodedModelsDecodeWithExactCountsEnvelopesAndFarRatios() throws {
        XCTAssertEqual(Wave.encoded.count, 14)
        XCTAssertEqual(Set(Wave.encoded.keys), Set(Wave.allEncodedNames))
        XCTAssertEqual(Wave.far.count, 5)

        struct Spec {
            let name: String
            let nearTris: Int
            let farTris: Int?
            let size: (x: Float, y: Float, z: Float)
        }
        let specs: [Spec] = [
            Spec(name: Wave.motorDinghyName, nearTris: 632, farTris: 236, size: (5.00, 2.10, 1.55)),
            Spec(name: Wave.offshoreTrawlerName, nearTris: 1_188, farTris: 500, size: (12.00, 4.10, 5.60)),
            Spec(name: Wave.workboatName, nearTris: 968, farTris: 396, size: (9.00, 4.00, 3.60)),
            Spec(name: Wave.gantryCraneName, nearTris: 448, farTris: 176, size: (42.00, 14.00, 28.00)),
            Spec(name: Wave.pierModuleName, nearTris: 640, farTris: 268, size: (28.00, 14.00, 3.20)),
            Spec(name: Wave.campDomeTentName, nearTris: 304, farTris: nil, size: (3.00, 2.60, 1.70)),
            Spec(name: Wave.campRidgeTentName, nearTris: 180, farTris: nil, size: (4.00, 2.80, 1.90)),
            Spec(name: Wave.campFirepitName, nearTris: 284, farTris: nil, size: (1.40, 1.40, 0.55)),
            Spec(name: Wave.campTableSetName, nearTris: 180, farTris: nil, size: (2.20, 1.80, 0.70)),
        ]

        var campTotal = 0
        for spec in specs {
            let near = try XCTUnwrap(Wave.model(spec.name), spec.name)
            assertValidMesh(near, expectedTriangles: spec.nearTris, size: spec.size)
            if spec.name.hasPrefix("coastal-camp-") { campTotal += near.triangleCount }

            if let expectedFar = spec.farTris {
                let far = try XCTUnwrap(Wave.far[spec.name], spec.name + "-far")
                assertValidMesh(far, expectedTriangles: expectedFar, size: spec.size)
                // Near and far share the exact origin and 3-axis bounding box.
                XCTAssertEqual(far.minimum.x, near.minimum.x, accuracy: 0.001, spec.name)
                XCTAssertEqual(far.maximum.x, near.maximum.x, accuracy: 0.001, spec.name)
                XCTAssertEqual(far.minimum.y, near.minimum.y, accuracy: 0.001, spec.name)
                XCTAssertEqual(far.maximum.y, near.maximum.y, accuracy: 0.001, spec.name)
                XCTAssertEqual(far.minimum.z, near.minimum.z, accuracy: 0.001, spec.name)
                XCTAssertEqual(far.maximum.z, near.maximum.z, accuracy: 0.001, spec.name)
                let ratio = Double(far.triangleCount) / Double(near.triangleCount)
                XCTAssertGreaterThan(ratio, 0.35, spec.name)
                XCTAssertLessThan(ratio, 0.45, spec.name)
            } else {
                XCTAssertNil(Wave.far[spec.name], spec.name + " should not have a far variant")
            }
        }
        XCTAssertEqual(campTotal, 948, "Wave B2-B camp quartet must total 948 triangles")
    }

    /// Shared 14-slot palette uses existing ``Map3DPalette`` colours exclusively
    /// (zero custom RGBs), every slot is distinct, every vertex in all 14 models
    /// is ``Map3DVertex/plain`` (zero glowing vertices, including the firepit),
    /// and `Map3DHarborWaveB2.swift` introduces no inline `rgb(0x...)` literals.
    func testShared14SlotPaletteUsesOnlyMap3DPaletteAndZeroGlow() throws {
        let expectedSlots: [(String, UInt32, UInt32)] = [
            ("hullWhite", Map3DPalette.tileWhite, 0xEDEFF0),
            ("wallCream", Map3DPalette.schoolWalls, 0xEFE5CF),
            ("deckSand", Map3DPalette.limestoneWarm, 0xDDD2BE),
            ("concrete", Map3DPalette.concrete, 0xCFCBC2),
            ("stoneDark", Map3DPalette.arcade, 0x6F6A64),
            ("harborNavy", Map3DPalette.kyushuNavy, 0x214168),
            ("harborBlue", Map3DPalette.canopy, 0x2F6DB5),
            ("harborGreen", Map3DPalette.patinaGreen, 0x6D8E82),
            ("hullBottom", Map3DPalette.containers[0], 0xB65C4E),
            ("steel", Map3DPalette.steel, 0x8A9099),
            ("rubberDark", Map3DPalette.mtrCharcoal, 0x464B51),
            ("windowPane", Map3DPalette.paneSky, 0x7A93A6),
            ("timber", Map3DPalette.timber, 0x9A7657),
            ("safetyYellow", Map3DPalette.slatGold, 0xA8904A),
        ]
        XCTAssertEqual(Wave.meshPalette.count, 14)
        XCTAssertEqual(Set(Wave.meshPalette).count, 14, "all 14 palette slots must be pairwise distinct")
        for (index, slot) in expectedSlots.enumerated() {
            XCTAssertEqual(Wave.meshPalette[index], slot.1, "slot \(index) \(slot.0) must match Map3DPalette")
            XCTAssertEqual(Wave.meshPalette[index], Map3DColor.rgb(slot.2), "slot \(index) \(slot.0) hex mismatch")
        }

        let paletteSet = Set(Wave.meshPalette)
        for name in Wave.allEncodedNames {
            let model = try XCTUnwrap(Wave.model(name), name)
            XCTAssertTrue(model.vertices.allSatisfy { $0.layer == Map3DVertex.plain }, "\(name) must have zero glowing vertices")
            XCTAssertTrue(model.vertices.allSatisfy { paletteSet.contains($0.color) }, "\(name) uses colour outside shared 14-slot palette")
        }

        // Explicitly confirm camp firepit is completely unlit.
        let firepit = try XCTUnwrap(Wave.campFirepit)
        XCTAssertEqual(firepit.vertices.filter { $0.layer != Map3DVertex.plain }.count, 0)

        // Guard against any custom inline rgb(...) literals in Map3DHarborWaveB2.swift.
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/GamePresentation/Map3DHarborWaveB2.swift"), encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: #"\brgb(?:Color)?\(0x[0-9A-Fa-f]{6}\)"#)
        let matches = pattern.matches(in: source, range: NSRange(source.startIndex..., in: source))
        XCTAssertEqual(matches.count, 0, "Map3DHarborWaveB2.swift must reference only Map3DPalette constants")
    }

    /// All three Wave B2-A working boats face +X (bow narrower than stern),
    /// rest their keel at z = 0, and paint their amidships antifouling hull
    /// bottom up to the documented waterline draft.
    func testWorkingFleetBowsAndWaterlineAlignment() throws {
        let boats: [(name: String, waterline: Float, midSpanX: Float, hullPaintCeiling: Float)] = [
            (Wave.motorDinghyName, Wave.motorDinghyWaterline, 0.8, 0.45),
            (Wave.offshoreTrawlerName, Wave.offshoreTrawlerWaterline, 2.0, 0.90),
            (Wave.workboatName, Wave.workboatWaterline, 1.5, 0.75),
        ]
        for entry in boats {
            let near = try XCTUnwrap(Wave.model(entry.name), entry.name)
            let far = try XCTUnwrap(Wave.far[entry.name], entry.name + "-far")
            for model in [near, far] {
                let length = model.maximum.x - model.minimum.x
                let bowHalfBeam = model.vertices.filter { $0.x > model.maximum.x - 0.15 * length }.map { abs($0.y) }.max() ?? .infinity
                let sternHalfBeam = model.vertices.filter { $0.x < model.minimum.x + 0.15 * length }.map { abs($0.y) }.max() ?? 0
                XCTAssertLessThan(bowHalfBeam, sternHalfBeam, model.name + " bow must taper towards +x")

                // Exclude upper lifebuoy on motor dinghy (z >= 0.49 m) when sampling amidships hull bottom.
                let bottom = model.vertices.filter {
                    $0.color == Map3DPalette.containers[0] && abs($0.x) < entry.midSpanX && $0.z < entry.hullPaintCeiling
                }
                XCTAssertEqual(try XCTUnwrap(bottom.map(\.z).max()), entry.waterline, accuracy: 0.015, model.name)
            }
            XCTAssertEqual(Wave.boatOriginZ(waterLevel: 0.30, waterline: entry.waterline), 0.30 - entry.waterline, accuracy: 0.0001)
        }
    }

    /// Modular pier deck rests at z = 2.00 m (origin at `quayTop - 2.00`),
    /// gantry crane feet rest at z = 0 (`quayTop`), both align on rail centres
    /// X = ±6.40 m, and the crane boom clears the +14.00 m pier fenders by 12.00 m.
    func testGantryCraneAndPierModuleAlignmentAndCargoBerthAssembly() throws {
        let pier = try XCTUnwrap(Wave.pierModule)
        let crane = try XCTUnwrap(Wave.gantryCrane)

        XCTAssertEqual(pier.minimum.x, -14.0, accuracy: 0.001)
        XCTAssertEqual(pier.maximum.x, 14.0, accuracy: 0.001)
        XCTAssertEqual(pier.minimum.y, -7.0, accuracy: 0.001)
        XCTAssertEqual(pier.maximum.y, 7.0, accuracy: 0.001)
        XCTAssertEqual(pier.minimum.z, 0.0, accuracy: 0.001)
        XCTAssertEqual(pier.maximum.z, 3.2, accuracy: 0.001)
        XCTAssertEqual(ray(Map3DPoint(0, 0, 2.01), Map3DPoint(0, 0, -1), pier), 0.01, accuracy: 0.001, "pier deck at z = 2.00 m")

        XCTAssertEqual(crane.minimum.x, -16.0, accuracy: 0.001)
        XCTAssertEqual(crane.maximum.x, 26.0, accuracy: 0.001)
        XCTAssertEqual(crane.maximum.x - pier.maximum.x, 12.0, accuracy: 0.001, "seaward boom reaches 12 m past pier fenders")
        XCTAssertEqual(crane.minimum.y, -7.0, accuracy: 0.001)
        XCTAssertEqual(crane.maximum.y, 7.0, accuracy: 0.001)
        XCTAssertEqual(crane.minimum.z, 0.0, accuracy: 0.001)
        XCTAssertEqual(crane.maximum.z, 28.0, accuracy: 0.001)

        // Gantry bogie feet at z = 0 sit symmetrically on X = ±6.40 m.
        let feet = crane.vertices.filter { $0.z < 0.01 }
        let landX = feet.filter { $0.x < 0 }.map(\.x)
        let seaX = feet.filter { $0.x > 0 }.map(\.x)
        let landMin = try XCTUnwrap(landX.min()), landMax = try XCTUnwrap(landX.max())
        let seaMin = try XCTUnwrap(seaX.min()), seaMax = try XCTUnwrap(seaX.max())
        XCTAssertEqual((landMin + landMax) / 2, -Wave.gantryCraneRailHalfGaugeX, accuracy: 0.01)
        XCTAssertEqual((seaMin + seaMax) / 2, Wave.gantryCraneRailHalfGaugeX, accuracy: 0.01)

        // Pier deck rail grooves (stoneDark near z = 2.00) straddle X = ±6.40 m.
        let grooves = pier.vertices.filter { $0.color == Map3DPalette.arcade && $0.z >= 1.85 && $0.z <= 2.05 }
        let landGroove = grooves.filter { $0.x > -7.0 && $0.x < -5.8 }.map(\.x)
        let seaGroove = grooves.filter { $0.x > 5.8 && $0.x < 7.0 }.map(\.x)
        let landGrooveMin = try XCTUnwrap(landGroove.min()), landGrooveMax = try XCTUnwrap(landGroove.max())
        let seaGrooveMin = try XCTUnwrap(seaGroove.min()), seaGrooveMax = try XCTUnwrap(seaGroove.max())
        XCTAssertEqual((landGrooveMin + landGrooveMax) / 2, -Wave.gantryCraneRailHalfGaugeX, accuracy: 0.01)
        XCTAssertEqual((seaGrooveMin + seaGrooveMax) / 2, Wave.gantryCraneRailHalfGaugeX, accuracy: 0.01)

        // Vertical datum helpers & 3-crane 4-span cargo berth assembly.
        XCTAssertEqual(Wave.pierOriginZ(quayTop: 2.30), 0.30, accuracy: 0.0001)
        XCTAssertEqual(Wave.craneOriginZ(quayTop: 2.30), 2.30, accuracy: 0.0001)

        let bareBerth = Map3DCoastalKit.cargoBerthModel(includeFleet: false, far: false)
        XCTAssertEqual(bareBerth.triangleCount, 3_904, "3 cranes + 4 pier spans = 3,904 triangles")

        let fullNear = Map3DCoastalKit.cargoBerthModel(quayTop: 2.00, waterLevel: 0, includeFleet: true, far: false)
        let fullFar = Map3DCoastalKit.cargoBerthModel(quayTop: 2.00, waterLevel: 0, includeFleet: true, far: true)
        XCTAssertEqual(fullNear.triangleCount, 3_904 + 1_188 + 968)
        XCTAssertEqual(fullFar.triangleCount, 4 * 268 + 3 * 176 + 500 + 396)
        XCTAssertLessThan(fullFar.triangleCount, fullNear.triangleCount)

        let placements = Map3DCoastalKit.cargoBerthPlacements(quayTop: 2.30, waterLevel: 0.30, includeFleet: true)
        XCTAssertEqual(placements.filter { $0.asset == .pierModule }.count, 4)
        XCTAssertEqual(placements.filter { $0.asset == .gantryCrane }.count, 3)
        for p in placements where p.asset == .pierModule {
            XCTAssertEqual(p.position.z, 0.30, accuracy: 0.0001, "pier origin = quayTop - 2.00")
        }
        for p in placements where p.asset == .gantryCrane {
            XCTAssertEqual(p.position.z, 2.30, accuracy: 0.0001, "crane base = quayTop")
        }
        let trawler = try XCTUnwrap(placements.first { $0.asset == .offshoreTrawler })
        let workboat = try XCTUnwrap(placements.first { $0.asset == .workboat })
        XCTAssertEqual(trawler.position.z, 0.30 - Wave.offshoreTrawlerWaterline, accuracy: 0.0001)
        XCTAssertEqual(workboat.position.z, 0.30 - Wave.workboatWaterline, accuracy: 0.0001)
        XCTAssertGreaterThan(trawler.position.x - 2.05, Wave.pierModuleHalfWidthX, "trawler clears pier fenders")
        XCTAssertGreaterThan(workboat.position.x - 2.00, Wave.pierModuleHalfWidthX, "workboat clears pier fenders")
    }

    /// Upgraded `Map3DCoastalKit` parts, `HarborAsset` catalog, and `PlacedKitLayout`
    /// wharf/marina integration keep all existing `Map3DCoastalRedesign` assets untouched
    /// and register nothing into `Map3DModelPack.standard`.
    func testCoastalKitAndShoreIntegrationPreservesCoastalRedesign() throws {
        // Upgraded parts resolve to Wave B2 models.
        XCTAssertEqual(Map3DCoastalKit.model(for: .motorDinghy).triangleCount, 632)
        XCTAssertEqual(try XCTUnwrap(Map3DCoastalKit.farModel(for: .motorDinghy)).triangleCount, 236)
        XCTAssertEqual(Map3DCoastalKit.model(for: .domeTent).triangleCount, 304)
        XCTAssertEqual(Map3DCoastalKit.model(for: .ridgeTent).triangleCount, 180)
        XCTAssertEqual(Map3DCoastalKit.model(for: .firePit).triangleCount, 284)
        XCTAssertEqual(Map3DCoastalKit.model(for: .campTable).triangleCount, 180)

        // All 4 HarborAssets decode near & far with valid unit connector normals.
        XCTAssertEqual(Map3DCoastalKit.HarborAsset.allCases.count, 4)
        for asset in Map3DCoastalKit.HarborAsset.allCases {
            let near = try XCTUnwrap(Map3DCoastalKit.model(for: asset, far: false), asset.id)
            let far = try XCTUnwrap(Map3DCoastalKit.model(for: asset, far: true), asset.id + "-far")
            XCTAssertGreaterThan(near.triangleCount, far.triangleCount, asset.id)
            XCTAssertEqual(near.minimum.z, 0, accuracy: 0.001, asset.id)
            for connector in asset.connectors {
                XCTAssertEqual(connector.normal.dot(connector.normal), 1, accuracy: 0.0001, asset.id)
            }
        }

        // Wharf and marina shore layouts carry motorDinghy-far in farAfloat.
        let wharfShore = try XCTUnwrap(Map3DScene.Builder.placedKitLayouts[.wharf]?.first?.shore)
        let marinaShore = try XCTUnwrap(Map3DScene.Builder.placedKitLayouts[.marina]?.first?.shore)
        let expectedWharfFarAfloat = 2 * (try XCTUnwrap(Map3DCoastalRedesign.far[Map3DCoastalRedesign.fishingBoatName])).triangleCount + 236
        XCTAssertEqual(wharfShore.farAfloat.triangleCount, expectedWharfFarAfloat)
        XCTAssertEqual(marinaShore.farAfloat.triangleCount, 236)

        // Existing Map3DCoastalRedesign 5 models & 4 far variants remain untouched.
        XCTAssertEqual(Map3DCoastalKit.model(for: .auctionShelter).triangleCount, 1_432)
        XCTAssertEqual(Map3DCoastalKit.model(for: .beaconTower).triangleCount, 1_192)
        XCTAssertEqual(try XCTUnwrap(Map3DCoastalRedesign.fishingBoat).triangleCount, 690)
        XCTAssertEqual(try XCTUnwrap(Map3DCoastalRedesign.clubhouse).triangleCount, 980)
        XCTAssertEqual(try XCTUnwrap(Map3DCoastalRedesign.sailboat).triangleCount, 386)
        XCTAssertEqual(Map3DCoastalRedesign.far.count, 4)
        XCTAssertEqual(try XCTUnwrap(Map3DCoastalKit.farModel(for: .auctionShelter)).triangleCount, 680)
        XCTAssertEqual(try XCTUnwrap(Map3DCoastalKit.farModel(for: .beaconTower)).triangleCount, 428)

        // None of the Wave B2 models register in Map3DModelPack.standard.
        for name in Wave.allEncodedNames {
            XCTAssertNil(Map3DModelPack.standard.index(of: name), "\(name) must not register in standard pack")
        }
    }

    private func assertValidMesh(_ model: Map3DModelPack.Model, expectedTriangles: Int, size: (x: Float, y: Float, z: Float),
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(model.triangleCount, expectedTriangles, model.name, file: file, line: line)
        XCTAssertLessThanOrEqual(model.triangleCount, Map3DModelPack.Model.maximumTriangles, model.name, file: file, line: line)
        XCTAssertEqual(model.maximum.x - model.minimum.x, size.x, accuracy: 0.011, model.name + " length", file: file, line: line)
        XCTAssertEqual(model.maximum.y - model.minimum.y, size.y, accuracy: 0.011, model.name + " width", file: file, line: line)
        XCTAssertEqual(model.minimum.z, 0, accuracy: 0.001, model.name + " rests on z=0", file: file, line: line)
        XCTAssertEqual(model.maximum.z, size.z, accuracy: 0.011, model.name + " height", file: file, line: line)
        XCTAssertTrue(model.vertices.contains { $0.nz < -0.5 }, model.name + " missing underside", file: file, line: line)
        for v in model.vertices {
            XCTAssertTrue([v.x, v.y, v.z, v.nx, v.ny, v.nz].allSatisfy(\.isFinite), model.name, file: file, line: line)
            XCTAssertEqual(v.color >> 24, 255, model.name, file: file, line: line)
            XCTAssertEqual(v.nx * v.nx + v.ny * v.ny + v.nz * v.nz, 1, accuracy: 0.0001, model.name, file: file, line: line)
        }
        for i in stride(from: 0, to: model.vertices.count, by: 3) {
            let t = model.vertices[i..<i + 3].map { Map3DPoint($0.x, $0.y, $0.z) }
            let cross = (t[1] - t[0]).cross(t[2] - t[0])
            XCTAssertGreaterThan(cross.dot(cross), 1e-15, model.name + " degenerate triangle", file: file, line: line)
        }
    }

    private func ray(_ origin: Map3DPoint, _ direction: Map3DPoint, _ model: Map3DModelPack.Model) -> Float {
        var result = Float.infinity
        for i in stride(from: 0, to: model.vertices.count, by: 3) {
            let p = model.vertices[i..<i + 3].map { Map3DPoint($0.x, $0.y, $0.z) }
            let e = p[1] - p[0], f = p[2] - p[0], h = direction.cross(f), det = e.dot(h)
            if abs(det) < 0.0000001 { continue }
            let s = origin - p[0], u = s.dot(h) / det, q = s.cross(e), v = direction.dot(q) / det, d = f.dot(q) / det
            if u >= -0.00001 && v >= -0.00001 && u + v <= 1.00001 && d > 0.00001 { result = min(result, d) }
        }
        return result
    }
}
